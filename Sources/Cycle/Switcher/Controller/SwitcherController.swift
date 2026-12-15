import AppKit
import CoreGraphics
import CycleCore

/// Session state machine — the equivalent of DockDoor's `WindowSwitcherController`
/// (`_sessionWindowIDs`, `_selectedIndex`, `_isActive`, `_sessionGeneration`,
/// `_mouseSelectionHasMoved`, `_pendingActivationMode`, …) together with its
/// `WindowSwitcherLifecycle` (delayed presentation task, outside-click monitor).
@MainActor
final class SwitcherController {
	let state = SwitcherState()
	let tap = KeyboardTap()
	let mru = MRUTracker()
	let thumbnails: ThumbnailCache
	let settings: Settings
	let permissions: Permissions
	let permissionsWindow: PermissionsWindow
	lazy var panel = SwitcherPanel(state: state, controller: self)
	/// Cycle's settings: under the gear during a session, or on its own when reopened.
	private(set) lazy var settingsPanel: SettingsPanelController = {
		let panel = SettingsPanelController(
			host: self, settings: settings, permissions: permissions,
			permissionsWindow: permissionsWindow)
		panel.settings.observer = self
		return panel
	}()

	/// Where the current session is, and what it has counted so far.
	var session = SwitcherSession()
	var phase: SwitcherSession.Phase { session.phase }
	var generation: Int { session.generation }
	/// True while the session owns the keyboard.
	var ownsKeyboard: Bool { session.ownsKeyboard }
	let loader = WindowLoader()
	let focuser = FocusQueue()
	/// Asks for the Accessibility grant until there is one, so the tap can start.
	var trustPoll: Timer?
	/// Catches a modifier release the tap missed (it can be briefly disabled), so a
	/// session never stays open eating keys.
	var modifierWatchdog: Timer?
	/// Thumbnails younger than this are reused instead of captured again.
	let thumbnailMaxAge: TimeInterval = 3

	var presentationWork: DispatchWorkItem?
	var outsideClickMonitor: Any?
	var mouseSelectionInitialLocation: CGPoint?

	var tapIsRunning: Bool { tap.isRunning }

	// Drag-to-tile (see SwitcherController+Tiling).
	let dragTracker = DragTracker()
	let tiling: TilingCoordinator
	/// Grips on the board's dividers during a session.
	let boardDividers = DividerHandles(style: .board)
	private(set) lazy var tilingOverlay: TilingOverlayPanel = {
		let overlay = TilingOverlayPanel(state: state)
		overlay.delegate = self
		return overlay
	}()
	/// The board's hit layer, for picking up its tiles.
	let boardTilePanel = BoardTilePanel()
	/// The click that ends a drag reaches the card too; it mustn't switch windows.
	var ignoresNextClick = false
	/// The gap and margin the tiled windows were last placed with; changing either in
	/// settings re-tiles them (after a short pause, while a slider is still moving).
	var tilingSpacing: (gap: Double, margin: Double)
	var retileWork: DispatchWorkItem?
	/// The card under the pointer, whether or not hovering has selected it.
	var pointerWindowID: CGWindowID?
	/// The menu bar icon, while it's turned on.
	private(set) lazy var menuBarItem = MenuBarItem(settings: settings)
	/// A context menu is open: the session stays open until it closes.
	var isShowingMenu = false
	/// Counts notes shown, so a note's timer only dismisses that note.
	var noticeSerial = 0
	/// What went wrong with no session open to say so.
	var untoldProblems = UntoldProblems()
	/// Switches the board to the display chip the pointer rests on, mid-drag.
	var displayDwellWork: DispatchWorkItem?

	var isActive: Bool { phase == .active }
	var panelFrame: CGRect? { panel.frame }
	var panelScreen: NSScreen? { panel.screen }
	func panelOwns(_ window: NSWindow?) -> Bool { panel.owns(window) }

	init(settings: Settings, permissions: Permissions, permissionsWindow: PermissionsWindow) {
		self.settings = settings
		self.permissions = permissions
		self.permissionsWindow = permissionsWindow
		thumbnails = ThumbnailCache(settings: settings)
		tiling = TilingCoordinator(settings: settings)
		tilingSpacing = (gap: settings.tilingGap, margin: settings.tilingMargin)
	}

	func trace(_ message: @autoclosure () -> String) {
		guard ProcessInfo.processInfo.environment["CYCLE_TRACE"] != nil else { return }
		FileHandle.standardError.write(
			Data("[\(Date().timeIntervalSince1970)] \(message())\n".utf8))
	}

	func start() {
		precondition(tap.delegate == nil, "the controller starts once")
		// `cycle.config` edited by hand: see `configChangedOutside`.
		settings.store.delegate = self
		settings.store.watch()
		if settings.store.isFailing { configNotSaved() }
		precondition(settings.store.delegate === self, "hand edits are applied")
		tiling.start()
		mru.start()
		setUpDragTracker()
		setUpBoard()
		setUpBoardTiles()
		listenForRemoteRequests()
		menuBarItem.delegate = self
		menuBarItem.update()
		tap.delegate = self
		startTapWhenTrusted()
		precondition(tap.delegate === self, "the tap has somewhere to send keys")
	}

	func startTapWhenTrusted() {
		if AXIsProcessTrusted(), tap.start() { return }
		precondition(!tap.isRunning, "a running tap needs no retry")
		guard trustPoll == nil else { return }
		// P2 exception: this timer MAY repeat with no limit, because macOS doesn't announce the
		// Accessibility grant. It MUST stop once the tap starts, and each check MUST stay one
		// cheap call.
		trustPoll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
			MainActor.assumeIsolated {
				guard let self, AXIsProcessTrusted(), self.tap.start() else { return }
				self.trustPoll?.invalidate()
				self.trustPoll = nil
			}
		}
		precondition(trustPoll != nil, "the grant is waited for")
	}

	// MARK: Session

	/// Starts a session at once and loads the window list in the background, so the tap
	/// returns immediately however long the scan takes.
	func begin(backward: Bool) {
		session.begin(
			backward: backward, modifier: settings.modifier, mode: settings.activationMode)
		let thisGeneration = generation
		trace("begin gen=\(generation)")
		mouseSelectionInitialLocation = nil
		state.searchQuery = ""
		startWatchdog()

		loader.load(includeWindowless: settings.showWindowlessApps) { [weak self] snapshot in
			self?.loaded(snapshot, generation: thisGeneration)
		}

		// A quick tap-and-release switches without ever drawing the panel.
		let work = DispatchWorkItem { [weak self] in
			guard let self, self.generation == thisGeneration else { return }
			if self.session.delayPassed() { self.present() }
		}
		presentationWork = work
		precondition(phase == .loading, "a session starts by loading")
		precondition(settings.panelDelay >= 0, "the panel's delay is never negative")
		DispatchQueue.main.asyncAfter(deadline: .now() + settings.panelDelay, execute: work)
	}

	func loaded(_ snapshot: WindowEnumerator.Snapshot, generation thisGeneration: Int) {
		guard generation == thisGeneration, phase == .loading else { return }
		trace(
			"loaded \(snapshot.windows.count) windows commits=\(session.commitsWhenLoaded)"
				+ " presents=\(session.presentsWhenLoaded)")
		tiling.sessionLoaded(snapshot.windows)
		mru.touchFrontmost()
		var windows = mru.sort(snapshot)
		if settings.currentSpaceOnly { windows.removeAll { $0.isOnOtherSpace } }
		if !settings.includeHiddenWindows {
			windows.removeAll { $0.isMinimized || $0.isAppHidden }
		}
		guard !windows.isEmpty else { return end() }

		state.recentOrder = windows
		state.allWindows = windows
		state.windows = windows
		state.images = [:]
		state.tints = [:]
		state.showsPreviews = settings.showPreviews
		for window in windows {
			if let cached = thumbnails.cached(window.id) { showCapture(cached, for: window.id) }
		}
		let count = windows.count
		state.selectedID = windows[session.loaded(count: count)].id
		// Grouped layout: keep each app's windows together, starting from the same
		// most-recent window.
		if settings.layout == .grouped {
			state.allWindows = SwitcherGroup.groupedOrder(windows)
			state.windows = state.allWindows
		}
		precondition(state.selectedID != nil, "a non-empty list has a selection")
		precondition(state.windows.count == count, "grouping reorders windows, never drops them")
		thumbnails.prune(keeping: Set(windows.map(\.id)))
		if session.commitsWhenLoaded { return commitNow() }
		if session.presentsWhenLoaded { present() }
	}

	func present() {
		guard phase == .active else { return }
		precondition(outsideClickMonitor == nil, "a session is shown once")
		mouseSelectionInitialLocation = NSEvent.mouseLocation
		trace("present")
		panel.show()
		dragTracker.start()
		showBoard()
		captureThumbnails()
		tellProblems()
		// A right-click outside undoes instead (the event tap sees it first).
		outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) {
			[weak self] _ in
			MainActor.assumeIsolated { self?.cancel() }
		}
	}

	/// Captures only once the panel is on screen: a quick tap never captures, and a burst
	/// of sessions reuses thumbnails taken in the last few seconds.
	func captureThumbnails() {
		let thisGeneration = generation
		let ids = state.windows.filter { !$0.isWindowless }.map(\.id)
		precondition(Set(ids).count == ids.count, "each window is captured once")
		precondition(phase != .idle, "thumbnails are for a session")
		thumbnails.capture(ids, best: false, maxAge: thumbnailMaxAge) { [weak self] id, captured in
			guard let self, self.generation == thisGeneration else { return }
			self.showCapture(captured, for: id)
		}
	}

	/// Puts a capture on its card. Only the session's windows have cards, so the images
	/// never outnumber them, and the next session starts from none.
	func showCapture(_ captured: ThumbnailCache.Captured, for id: CGWindowID) {
		guard state.allWindows.contains(where: { $0.id == id }) else { return }
		state.images[id] = captured.image
		state.tints[id] = captured.tint
		precondition(state.images.count <= state.allWindows.count, "an image per window at most")
	}

	func commit() {
		let before = phase
		defer {
			precondition(phase != .active || before == .active, "committing never shows a session")
		}
		switch phase {
		case .loading:
			session.commitWhenLoaded()
			presentationWork?.cancel()
			stopWatchdog()
		case .active:
			commitNow()
		case .idle:
			break
		}
	}

	func commitNow() {
		let target = state.selected
		end()
		precondition(phase == .idle, "the session is over before the switch")
		guard let target else { return }
		precondition(target.id != 0, "window 0 means no window")
		focuser.focus(target)
		mru.touch(target.id)
	}

	func cancel() {
		guard phase != .idle else { return }
		end()
	}

	func end() {
		trace("end phase=\(phase)")
		session.end()
		stopWatchdog()
		presentationWork?.cancel()
		presentationWork = nil
		if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
		outsideClickMonitor = nil
		thumbnails.cancelPending()
		if state.isShowingSettings { closeSettings() }
		dragTracker.stop()
		cancelDrag()
		hideBoard()
		state.evaporating = nil
		pointerWindowID = nil
		state.markedIDs = []
		state.tilingNotice = nil
		panel.hide()
		precondition(outsideClickMonitor == nil, "the click monitor goes with the session")
		precondition(modifierWatchdog == nil, "the watchdog goes with the session")
	}

	func startWatchdog() {
		stopWatchdog()
		let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
			MainActor.assumeIsolated { self?.checkModifier() }
		}
		precondition(modifierWatchdog == nil, "one watchdog at a time")
		RunLoop.main.add(timer, forMode: .common)
		modifierWatchdog = timer
		precondition(timer.isValid, "the watchdog is running")
	}

	func stopWatchdog() {
		modifierWatchdog?.invalidate()
		modifierWatchdog = nil
	}

	func checkModifier() {
		let isUp = ownsKeyboard && holdsOnModifier && !modifierPhysicallyHeld
		guard session.checkedModifier(isUp: isUp) else { return }
		precondition(ownsKeyboard, "only a session that owns the keyboard is committed")
		trace("watchdog commit")
		commit()
	}
}

extension SwitcherController: ConfigStoreDelegate {
	/// `cycle.config` was edited by hand: show the new values and apply them.
	func configChangedOutside() {
		settingsPanel.settings.reload()
		settingsChanged()
	}

	func configNotSaved() { saveFailed(.settings) }

	/// Cycle is quitting: saves what's still waiting.
	func savePending() {
		settings.store.savePending()
		tiling.savePending()
	}
}
