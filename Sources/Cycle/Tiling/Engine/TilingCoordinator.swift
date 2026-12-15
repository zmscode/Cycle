import AppKit
import CycleCore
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
	/// The remembered layouts couldn't be written to disk.
	func layoutsNotSaved()
}

@MainActor
final class TilingCoordinator {
	weak var delegate: (any TilingCoordinatorDelegate)?

	let store: TilingStore
	let tiler = WindowTiler()
	let loader = WindowLoader()
	let screenDividers = DividerHandles(style: .screen)
	private let memory: LayoutMemory
	let settings: Settings
	let watcher = TiledWindowWatcher()
	/// The apps awaited, and how often each has been looked through.
	private var restoreWait = RestoreWait()
	/// Apps a workspace is opening, by bundle id, until they've launched or failed to.
	var workspaceLaunches: Set<String> = []
	/// The grips' pending redraw.
	var dividerWork: DispatchWorkItem?
	/// Windows reported moved or resized, checked once they settle.
	private var movedWork: [CGWindowID: DispatchWorkItem] = [:]

	/// The divider being dragged, on the screen or the board.
	var resize: DividerResize?
	/// A live placement is running; the next waits here rather than queueing up.
	var isPlacingLive = false
	var pendingLive: TilingBoard?
	/// Recent tiling changes, for undo.
	var history = TilingHistory()
	/// How windows land in their slots, and the sizes their apps insist on. See +Fitting.
	var fit = TilingFit()
	/// Tiled windows that don't fit their slot, which the board outlines.
	var unfit: Set<CGWindowID> = []

	init(settings: Settings) {
		self.settings = settings
		memory = LayoutMemory(url: settings.store.directory.appending(path: "layouts.json"))
		store = TilingStore(
			remembered: settings.tilingRestoresLayouts ? memory.load() : [:],
			fillsGaps: settings.tilingFillsGaps)
		store.observer = self
		memory.delegate = self
		watcher.delegate = self
		setUpDividers()
		precondition(store.observer === self, "remembered layouts are saved")
		precondition(watcher.delegate === self, "closed and moved windows are heard")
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
			guard let app else { return }
			MainActor.assumeIsolated { self?.appLaunched(app) }
		}
	}

	/// Puts back the remembered windows that are open, and waits for the rest as their apps
	/// open them (apps reopen their windows over a while at login).
	func start() {
		if settings.tilingRestoresLayouts { awaitAwayApps(force: false) }
		refreshDividersSoon()
	}

	/// Saves layouts still waiting to be saved (Cycle is quitting).
	func savePending() { memory.savePending() }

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
		precondition(!label.isEmpty, "every change is named for undo")
		record(display, label: label)
		let left = store.save(layout, for: display, windows: windows)
		precondition(!left.contains(display), "the display laid out isn't one left behind")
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
		precondition(!store.tiledWindowIDs.contains(id), "the window is out of its layout")
		unfit.remove(id)
		keepTiledOnly()
		precondition(!unfit.contains(id), "an untiled window isn't outlined")
		delegate?.layoutChanged(display, store.layout(for: display))
		guard settings.tilingFillsGaps else { return refreshDividersSoon() }
		retileSoon([display])
	}

	/// Re-places every tiled window (the gap or margin changed).
	func retileAll() {
		precondition(Thread.isMainThread, "tiling runs on the main thread")
		precondition(!store.remembered.keys.contains(""), "every display has an ID")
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
		if !settings.tilingRestoresLayouts, store.hasAwayWindows {
			store.forgetAway()
			stopAwaitingRestored()
		}
		// Gap filling as last applied: turning it on closes the gaps away windows left.
		if settings.tilingFillsGaps != store.fillsGaps {
			store.fillsGaps = settings.tilingFillsGaps
			retileAll()
		}
		precondition(store.fillsGaps == settings.tilingFillsGaps, "gap filling is as last applied")
		precondition(
			settings.tilingRestoresLayouts || !store.hasAwayWindows, "no away windows kept")
		refreshDividersSoon()
	}

	// MARK: Events

	/// How long after a window closes its app has to report quitting.
	static let quitGrace: TimeInterval = 1
	/// The most moved windows waiting to be checked at once.
	static let movedWorkMax = 256
	/// How long a moved window is still before it's checked.
	static let settleTime: TimeInterval = 0.5

	func windowDestroyed(_ id: CGWindowID) {
		precondition(id != kCGNullWindowID, "a closed window had an ID")
		precondition(Thread.isMainThread, "Accessibility notifications arrive on the main thread")
		// P2 exception: this MAY wait a fixed time, because an app that quits closes its
		// windows before it's announced as gone, and its windows are then away (to come back),
		// not closed. What was lost MUST be worked out after the wait. A slower quit closes up
		// the layout as for a closed window.
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.quitGrace) { [weak self] in
			guard let self else { return }
			let loss = self.store.loss(of: id) { pid in
				NSRunningApplication(processIdentifier: pid)?.isTerminated == false
			}
			switch loss {
			case .window: self.closeTiled(id)
			case .app(let pid): self.appQuit(pid)
			}
		}
	}

	/// A tiled window moved or resized. Once it settles, if it isn't where Cycle put it
	/// (the user moved it), it leaves the layout; the grips follow either way.
	func windowChanged(_ id: CGWindowID) {
		guard resize == nil else { return }
		precondition(id != kCGNullWindowID, "a moved window has an ID")
		// Only tiled windows report moves, so this is full only if something's wrong; then
		// the move goes unchecked rather than the table growing.
		guard movedWork[id] != nil || movedWork.count < Self.movedWorkMax else { return }
		movedWork[id]?.cancel()
		let work = DispatchWorkItem { [weak self] in
			MainActor.assumeIsolated {
				guard let self else { return }
				self.movedWork[id] = nil
				if let frame = self.watcher.frame(of: id),
					let display = self.store.windowMoved(id, to: frame)
				{
					self.keepTiledOnly()
					self.delegate?.layoutChanged(display, self.store.layout(for: display))
				}
				self.refreshDividersSoon()
			}
		}
		movedWork[id] = work
		precondition(movedWork[id] === work, "only the latest check runs")
		// A debounce, not a wait: a drag sends many moves, and the check runs once they stop.
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleTime, execute: work)
	}

	/// Stops watching and outlining windows that have left every layout.
	func keepTiledOnly() {
		let tiled = store.tiledWindowIDs
		watcher.keep(only: tiled)
		unfit.formIntersection(tiled)
		precondition(unfit.isSubset(of: tiled), "only tiled windows are outlined")
	}

	private func closeTiled(_ id: CGWindowID) {
		guard let display = store.windowClosed(id) else { return }
		precondition(!store.tiledWindowIDs.contains(id), "a closed window leaves its layout")
		keepTiledOnly()
		precondition(!display.isEmpty, "a display has an ID")
		delegate?.layoutChanged(display, store.layout(for: display))
		guard settings.tilingFillsGaps else { return refreshDividersSoon() }
		retileSoon([display])
	}

	private func appQuit(_ pid: pid_t) {
		guard pid > 0 else { return }
		stopAwaiting(pid)
		precondition(Thread.isMainThread, "app notifications are handled on the main thread")
		let displays = store.appQuit(pid)
		guard !displays.isEmpty else { return }
		precondition(
			store.tiledWindowIDs.allSatisfy { store.pid(of: $0) != pid }, "its windows are away")
		keepTiledOnly()
		for display in displays { delegate?.layoutChanged(display, store.layout(for: display)) }
		guard settings.tilingFillsGaps else { return refreshDividersSoon() }
		retileSoon(displays)
	}

	private func appLaunched(_ app: NSRunningApplication) {
		guard let bundleID = app.bundleIdentifier, app.processIdentifier > 0 else { return }
		let forced = workspaceLaunches.remove(bundleID) != nil
		guard forced || settings.tilingRestoresLayouts, store.isAway(bundleID: bundleID) else {
			return
		}
		precondition(!workspaceLaunches.contains(bundleID), "a launch is awaited once")
		awaitWindows(of: app.processIdentifier, force: forced)
	}

	// MARK: Restoring

	/// Waits for the running apps with away windows (only those in `bundleIDs`, if given)
	/// to open them, and looks through what's open now.
	func awaitAwayApps(force: Bool, among bundleIDs: Set<String>? = nil) {
		for app in NSWorkspace.shared.runningApplications where app.processIdentifier > 0 {
			guard let bundleID = app.bundleIdentifier, store.isAway(bundleID: bundleID),
				bundleIDs?.contains(bundleID) ?? true
			else { continue }
			awaitWindows(of: app.processIdentifier, force: force)
		}
	}

	/// Looks for `pid`'s away windows now and each time it opens or retitles a window.
	private func awaitWindows(of pid: pid_t, force: Bool) {
		precondition(pid > 0, "only a running app has windows to wait for")
		watcher.awaitWindows(of: pid)
		// Too many apps awaited, or this one can't be watched: it's looked through just once.
		if watcher.awaitedApps.contains(pid) { restoreWait.start(pid, force: force) }
		restoreFromSnapshot(force: force)
	}

	private func stopAwaiting(_ pid: pid_t) {
		watcher.stopAwaiting(pid)
		restoreWait.stop(pid)
		precondition(!watcher.awaitedApps.contains(pid), "the app is no longer awaited")
	}

	/// Stops waiting on apps with nothing left away, or looked through often enough.
	private func stopAwaitingRestored() {
		let finished = restoreWait.finished { pid in
			let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
			return bundleID.map(store.isAway) ?? false
		}
		finished.forEach(stopAwaiting)
		precondition(restoreWait.apps == watcher.awaitedApps, "each app awaited is watched")
	}

	private func restoreFromSnapshot(force: Bool) {
		guard force || settings.tilingRestoresLayouts, store.hasAwayWindows else {
			return stopAwaitingRestored()
		}
		precondition(store.hasAwayWindows, "there's something to look for")
		restoreWait.look()
		loader.load(includeWindowless: false) { [weak self] snapshot in
			MainActor.assumeIsolated { self?.restore(from: snapshot.windows, force: force) }
		}
	}

	func restore(from windows: [SwitcherWindow], force: Bool = false) {
		defer { stopAwaitingRestored() }
		guard force || settings.tilingRestoresLayouts, store.hasAwayWindows else { return }
		let displays = store.bind(windows)
		guard !displays.isEmpty else { return }
		precondition(
			displays.allSatisfy { store.remembered[$0] != nil }, "bound into known layouts")
		precondition(!store.tiledWindowIDs.isEmpty, "binding tiles a window")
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
		precondition(Thread.isMainThread, "tiling runs on the main thread")
		precondition(displays.allSatisfy { !$0.isEmpty }, "every display has an ID")
		for display in displays {
			guard let screen = NSScreen.screen(uuid: display),
				let layout = store.layout(for: display)
			else { continue }
			place(
				TilingBoard.offscreen(on: screen, layout: layout, options: settings.tilingOptions),
				windows: windows,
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
		if let display, retry, let layout = fit.fitted(board, windows: windows) {
			_ = store.save(layout, for: display, windows: windows)
			board.layout = store.layout(for: display)
			delegate?.layoutChanged(display, board.layout)
		}
		let placements = board.placements(of: windows)
		guard !placements.isEmpty else { return refreshDividersSoon() }
		precondition(
			placements.allSatisfy { board.frames[$0.window.id] != nil }, "only tiled windows")
		precondition(display == nil || board.layout != nil, "a display's board has its layout")
		for placement in placements { watcher.watch(placement.window) }
		let number = store.startPlacing(placements.map(\.window.id))
		tiler.place(placements, animation: animated ? WindowAnimation.current(settings) : nil) {
			[weak self] outcome in
			guard let self else { return }
			for (id, frame) in outcome.frames {
				self.store.recordPlacement(id, frame: frame, from: number)
			}
			self.keepTiledOnly()
			self.delegate?.windowsPlaced(Array(outcome.frames.keys))
			self.refreshDividersSoon()
			if let display {
				self.checkFit(outcome, on: board, display: display, windows: windows, retry: retry)
			} else if !outcome.refused.isEmpty {
				self.unfit.formUnion(outcome.refused.intersection(self.store.tiledWindowIDs))
				self.delegate?.unfitChanged(self.unfit)
			}
		}
	}

	/// The board for `display` as it's laid out now, if the display is connected.
	func board(for display: String) -> (screen: NSScreen, board: TilingBoard)? {
		guard let screen = NSScreen.screen(uuid: display) else { return nil }
		return (
			screen,
			TilingBoard.offscreen(
				on: screen, layout: store.layout(for: display), options: settings.tilingOptions)
		)
	}
}

extension TilingCoordinator: TilingStoreObserver, TiledWindowWatcherDelegate, LayoutMemoryDelegate {
	func layoutsNotSaved(_ error: LayoutMemory.SaveError) { delegate?.layoutsNotSaved() }

	func rememberedChanged() {
		memory.save(store.remembered)
	}

	func windowsAppeared(in pid: pid_t) {
		restoreFromSnapshot(force: restoreWait.isForced(pid))
	}
}
