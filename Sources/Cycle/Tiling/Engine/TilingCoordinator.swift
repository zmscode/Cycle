import AppKit
import RiftCore

/// Runs tiling between and during sessions: applies dropped layouts, re-places windows
/// when the spacing changes, closes gaps when tiled windows close or their apps quit, puts
/// remembered layouts back when Cycle starts or a tiled app reopens, drives divider drags
/// (see +Resize) and the grips between tiled windows (+Dividers), and keeps the undo
/// history (+Undo).
@MainActor
protocol TilingCoordinatorDelegate: AnyObject {
	/// Windows were placed; the switcher refreshes their previews if it's open.
	func windowsPlaced(_ ids: [CGWindowID])
	/// A display's layout changed (or is changing, mid-drag); the board follows.
	func layoutChanged(_ display: String, _ layout: RiftLayout<CGWindowID>?)
	/// The windows that don't fit their slots changed.
	func unfitChanged(_ unfit: Set<CGWindowID>)
}

@MainActor
final class TilingCoordinator {
	weak var delegate: (any TilingCoordinatorDelegate)?

	let store: TilingStore
	let tiler = WindowTiler()
	let loader = WindowLoader()
	let screenDividers = DividerHandles(style: .screen)
	private let memory = LayoutMemory()
	let watcher = TiledWindowWatcher()
	private var restoreWork: [DispatchWorkItem] = []
	/// Gap filling as last applied: turning it on closes the gaps away windows left.
	private var fillsGaps = Settings.tilingFillsGaps
	/// Windows reported moved or resized, checked once they settle.
	private var movedWork: [CGWindowID: DispatchWorkItem] = [:]

	/// The divider being dragged, on the screen or the board.
	var resize: DividerResize?
	/// A live placement is running; the next waits here rather than queueing up.
	var isPlacingLive = false
	var pendingLive: TilingBoard?
	/// Recent tiling changes, newest last, for undo.
	var history: [TilingChange] = []
	/// The smallest size each app's windows have been seen to take (by bundle id); a zero
	/// side isn't known. See +Fitting.
	var minimumSizes: [String: CGSize] = [:]
	/// Tiled windows bigger than their slot, which the board outlines.
	var unfit: Set<CGWindowID> = []

	init() {
		store = TilingStore(remembered: Settings.tilingRestoresLayouts ? memory.load() : [:])
		store.observer = self
		watcher.delegate = self
		setUpDividers()
		assert(store.observer === self, "remembered layouts are saved")
		assert(watcher.delegate === self, "closed and moved windows are heard")
		let center = NSWorkspace.shared.notificationCenter
		center.addObserver(
			forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
		) { [weak self] note in
			let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
			guard let pid = app?.processIdentifier else { return }
			MainActor.assumeIsolated { self?.appQuit(pid) }
		}
		center.addObserver(
			forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
		) { [weak self] note in
			let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
			guard let bundleID = app?.bundleIdentifier else { return }
			MainActor.assumeIsolated { self?.appLaunched(bundleID) }
		}
	}

	/// Looks for remembered windows a few times after launch, as apps reopen at login.
	func start() {
		scheduleRestore(after: [1, 4, 10, 25, 60])
		refreshDividersSoon()
	}

	// MARK: Sessions

	/// `screen`'s layout, forgetting windows in `windows` that have moved.
	func layout(for screen: NSScreen, windows: [SwitcherWindow]) -> RiftLayout<CGWindowID>? {
		guard let display = screen.displayUUID else { return nil }
		return store.layout(for: display, windows: windows)
	}

	/// A session's window list arrived: a chance to bind remembered windows.
	func sessionLoaded(_ windows: [SwitcherWindow]) {
		restore(from: windows)
	}

	/// Saves `layout` for the board's screen and moves its windows into place. `label`
	/// names the change for undo ("Thirds", "Move").
	func apply(
		_ layout: RiftLayout<CGWindowID>, on board: TilingBoard, screen: NSScreen,
		windows: [SwitcherWindow], label: String
	) {
		guard let display = screen.displayUUID else { return }
		assert(!label.isEmpty, "every change is named for undo")
		record(display, label: label)
		let left = store.save(layout, for: display, windows: windows)
		assert(!left.contains(display), "the display laid out isn't one left behind")
		var board = board
		board.layout = store.layout(for: display)
		delegate?.layoutChanged(display, board.layout)
		place(board, windows: windows, display: display)
		// A window moved here from another display: that one closes up behind it.
		for other in left { delegate?.layoutChanged(other, store.layout(for: other)) }
		if !left.isEmpty { retile(left, windows: windows) }
	}

	/// Takes a window out of its layout (dragged off the board, or from a tile's menu),
	/// leaving it where it is; the others close up when gap filling is on.
	func untile(_ id: CGWindowID) {
		guard let display = store.display(of: id) else { return }
		record(display, label: "Untile")
		guard store.forget(id) != nil else { return }
		assert(!store.tiledWindowIDs.contains(id), "the window is out of its layout")
		unfit.remove(id)
		watcher.keep(only: store.tiledWindowIDs)
		assert(!unfit.contains(id), "an untiled window isn't outlined")
		delegate?.layoutChanged(display, store.layout(for: display))
		guard Settings.tilingFillsGaps else { return refreshDividersSoon() }
		retileSoon([display])
	}

	/// Re-places every tiled window (the gap or margin changed).
	func retileAll() {
		assert(Thread.isMainThread, "tiling runs on the main thread")
		assert(!store.remembered.keys.contains(""), "every display has an ID")
		loader.load(includeWindowless: false) { [weak self] snapshot in
			MainActor.assumeIsolated {
				guard let self else { return }
				self.retile(Set(self.store.remembered.keys), windows: snapshot.windows)
			}
		}
	}

	/// The settings changed: let go of away windows if restoring was turned off, redo the
	/// layouts if gap filling changed how away windows show, and redraw the grips.
	func settingsChanged() {
		if !Settings.tilingRestoresLayouts, store.hasAwayWindows { store.forgetAway() }
		if Settings.tilingFillsGaps != fillsGaps {
			fillsGaps = Settings.tilingFillsGaps
			retileAll()
		}
		assert(fillsGaps == Settings.tilingFillsGaps, "gap filling is as last applied")
		assert(Settings.tilingRestoresLayouts || !store.hasAwayWindows, "no away windows kept")
		refreshDividersSoon()
	}

	// MARK: Events

	func windowDestroyed(_ id: CGWindowID) {
		precondition(id != kCGNullWindowID, "a closed window had an ID")
		assert(Thread.isMainThread, "Accessibility notifications arrive on the main thread")
		// Wait a moment: windows also close when their app quits, which leaves them away
		// (to come back) rather than gone.
		DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
			guard let self, let pid = self.store.pid(of: id) else {
				self?.closeTiled(id)
				return
			}
			if NSRunningApplication(processIdentifier: pid)?.isTerminated ?? true {
				self.appQuit(pid)
			} else {
				self.closeTiled(id)
			}
		}
	}

	/// A tiled window moved or resized. Once it settles, if it isn't where Cycle put it
	/// (the user moved it), it leaves the layout; the grips follow either way.
	func windowChanged(_ id: CGWindowID) {
		guard resize == nil else { return }
		precondition(id != kCGNullWindowID, "a moved window has an ID")
		movedWork[id]?.cancel()
		let work = DispatchWorkItem { [weak self] in
			MainActor.assumeIsolated {
				guard let self else { return }
				self.movedWork[id] = nil
				if let frame = self.watcher.frame(of: id), !self.store.isWherePlaced(id, frame),
					let display = self.store.forget(id)
				{
					self.watcher.keep(only: self.store.tiledWindowIDs)
					self.delegate?.layoutChanged(display, self.store.layout(for: display))
				}
				self.refreshDividersSoon()
			}
		}
		movedWork[id] = work
		assert(movedWork[id] === work, "only the latest check runs")
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
	}

	private func closeTiled(_ id: CGWindowID) {
		guard let display = store.windowClosed(id) else { return }
		assert(!store.tiledWindowIDs.contains(id), "a closed window leaves its layout")
		watcher.keep(only: store.tiledWindowIDs)
		assert(!display.isEmpty, "a display has an ID")
		delegate?.layoutChanged(display, store.layout(for: display))
		guard Settings.tilingFillsGaps else { return refreshDividersSoon() }
		retileSoon([display])
	}

	private func appQuit(_ pid: pid_t) {
		guard pid > 0 else { return }
		assert(Thread.isMainThread, "app notifications are handled on the main thread")
		let displays = store.appQuit(pid)
		guard !displays.isEmpty else { return }
		assert(store.tiledWindowIDs.allSatisfy { store.pid(of: $0) != pid }, "its windows are away")
		watcher.keep(only: store.tiledWindowIDs)
		for display in displays { delegate?.layoutChanged(display, store.layout(for: display)) }
		guard Settings.tilingFillsGaps else { return refreshDividersSoon() }
		retileSoon(displays)
	}

	private func appLaunched(_ bundleID: String) {
		guard Settings.tilingRestoresLayouts, store.isAway(bundleID: bundleID) else { return }
		// Its windows take a moment to open (and longer to restore their state).
		scheduleRestore(after: [1.5, 4, 8, 15])
	}

	// MARK: Restoring

	/// Looks for away windows after each of `delays`. `force` looks even with layout
	/// restoring turned off (a workspace being applied).
	func scheduleRestore(after delays: [TimeInterval], force: Bool = false) {
		assert(delays.allSatisfy { $0 >= 0 }, "restores are looked for later, not earlier")
		restoreWork.forEach { $0.cancel() }
		restoreWork = delays.map { delay in
			let work = DispatchWorkItem { [weak self] in
				MainActor.assumeIsolated { self?.restoreFromSnapshot(force: force) }
			}
			DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
			return work
		}
		assert(restoreWork.count == delays.count, "one look per delay")
	}

	private func restoreFromSnapshot(force: Bool) {
		guard force || Settings.tilingRestoresLayouts, store.hasAwayWindows else {
			restoreWork.forEach { $0.cancel() }
			return
		}
		assert(store.hasAwayWindows, "there's something to look for")
		assert(force || Settings.tilingRestoresLayouts, "restoring is on, or forced")
		loader.load(includeWindowless: false) { [weak self] snapshot in
			MainActor.assumeIsolated { self?.restore(from: snapshot.windows, force: force) }
		}
	}

	func restore(from windows: [SwitcherWindow], force: Bool = false) {
		guard force || Settings.tilingRestoresLayouts, store.hasAwayWindows else { return }
		let displays = store.bind(windows)
		guard !displays.isEmpty else { return }
		assert(displays.allSatisfy { store.remembered[$0] != nil }, "bound into known layouts")
		assert(!store.tiledWindowIDs.isEmpty, "binding tiles a window")
		for display in displays { delegate?.layoutChanged(display, store.layout(for: display)) }
		retile(displays, windows: windows)
	}

	// MARK: Placing

	func retileSoon(_ displays: Set<String>) {
		loader.load(includeWindowless: false) { [weak self] snapshot in
			MainActor.assumeIsolated { self?.retile(displays, windows: snapshot.windows) }
		}
	}

	func retile(_ displays: Set<String>, windows: [SwitcherWindow]) {
		assert(Thread.isMainThread, "tiling runs on the main thread")
		assert(displays.allSatisfy { !$0.isEmpty }, "every display has an ID")
		for display in displays {
			guard let screen = NSScreen.screen(uuid: display),
				let layout = store.layout(for: display)
			else { continue }
			place(
				TilingBoard.offscreen(on: screen, layout: layout), windows: windows,
				display: display)
		}
	}

	/// Moves each window on `board` to its frame (gliding there when animation is on),
	/// then remembers where they landed and watches them for closing and moving. Given its
	/// `display`, windows known not to fit their slots get room first, and windows that
	/// turn out not to fit get it afterwards (see +Fitting).
	func place(
		_ board: TilingBoard, windows: [SwitcherWindow], animated: Bool = true,
		display: String? = nil, retry: Bool = true
	) {
		var board = board
		if let display, retry, let layout = fitted(board, windows: windows) {
			store.save(layout, for: display, windows: windows)
			board.layout = store.layout(for: display)
			delegate?.layoutChanged(display, board.layout)
		}
		let placements = Self.placements(for: board, windows: windows)
		guard !placements.isEmpty else { return refreshDividersSoon() }
		assert(placements.allSatisfy { board.frames[$0.window.id] != nil }, "only tiled windows")
		assert(display == nil || board.layout != nil, "a display's board has its layout")
		for placement in placements { watcher.watch(placement.window) }
		tiler.place(placements, animation: animated ? WindowAnimation.current : nil) {
			[weak self] placed in
			guard let self else { return }
			for (id, frame) in placed { self.store.recordPlacement(id, frame: frame) }
			self.watcher.keep(only: self.store.tiledWindowIDs)
			self.delegate?.windowsPlaced(Array(placed.keys))
			self.refreshDividersSoon()
			if let display {
				self.checkFit(placed, on: board, display: display, windows: windows, retry: retry)
			}
		}
	}

	static func placements(for board: TilingBoard, windows: [SwitcherWindow])
		-> [(window: SwitcherWindow, frame: CGRect)]
	{
		let byID = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
		let placements = board.frames.compactMap { id, frame in
			byID[id].map { (window: $0, frame: frame) }
		}
		assert(placements.count <= board.frames.count, "only tiled windows are placed")
		assert(placements.allSatisfy { !TilingSlot.isPlaceholder($0.window.id) }, "no empty slot")
		return placements
	}

	/// The board for `display` as it's laid out now, if the display is connected.
	func board(for display: String) -> (screen: NSScreen, board: TilingBoard)? {
		guard let screen = NSScreen.screen(uuid: display) else { return nil }
		return (screen, TilingBoard.offscreen(on: screen, layout: store.layout(for: display)))
	}
}

extension TilingCoordinator: TilingStoreObserver, TiledWindowWatcherDelegate {
	func rememberedChanged() {
		memory.save(store.remembered)
	}
}
