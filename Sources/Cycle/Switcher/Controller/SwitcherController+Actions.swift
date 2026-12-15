import AppKit
import CycleCore

/// Card actions (close, minimize, hide, quit, full screen) and re-reading windows after
/// they change.
extension SwitcherController {
	/// Runs a card action on the highlighted window, or on `id` when a card's button was
	/// clicked. The session stays open afterwards, like DockDoor's
	/// `windowSwitcherKeepOpenAfterWindowAction`, except for full screen, which needs focus.
	func perform(_ action: CardAction, on id: CGWindowID? = nil) {
		guard
			phase == .active,
			let window = id.flatMap({ id in state.windows.first { $0.id == id } }) ?? state.selected
		else { return }
		precondition(
			window.id != 0 || window.isWindowless, "only windowless apps have no window ID")
		precondition(
			state.allWindows.contains { $0.id == window.id }, "the action's window is listed")
		switch action {
		case .quit:
			WindowActions.quit(window)
			remove { $0.pid == window.pid }
		case .close:
			guard !window.isWindowless else { return }
			WindowActions.close(window)
			remove { $0.id == window.id }
		case .minimize:
			guard !window.isWindowless else { return }
			WindowActions.toggleMinimize(window)
			refreshSoon()
		case .hide:
			WindowActions.toggleHidden(window)
			refreshSoon()
		case .fullScreen:
			guard !window.isWindowless else { return }
			end()
			focuser.focus(window, then: WindowActions.toggleFullScreen)
			mru.touch(window.id)
		}
	}

	func remove(where predicate: (SwitcherWindow) -> Bool) {
		let windows = state.windows
		let index = windows.firstIndex { $0.id == state.selectedID } ?? 0
		precondition(index <= windows.count, "the selection is in the list or the list is empty")
		state.allWindows.removeAll(where: predicate)
		state.windows.removeAll(where: predicate)
		let left = Set(state.allWindows.map(\.id))
		state.images = state.images.filter { left.contains($0.key) }
		state.tints = state.tints.filter { left.contains($0.key) }
		if state.allWindows.isEmpty {
			cancel()
			return
		}
		if !state.windows.isEmpty {
			state.selectedID = state.windows[min(index, state.windows.count - 1)].id
		}
		precondition(state.windows.count <= windows.count, "removing never adds windows")
		panel.relayout()
	}

	/// How long an app is given to act on a minimize, hide or move before Cycle looks.
	static let appReactionTime: TimeInterval = 0.3

	/// Minimize / hide change what a card shows; re-read the list after the app reacts.
	func refreshSoon() {
		let thisGeneration = generation
		precondition(phase == .active, "only a shown session is refreshed")
		// P2 exception: this re-read MAY wait a fixed time, because no one event covers both
		// hide and minimize, and reading at once sees the old state. It MUST check that the
		// same session is still shown. A slower app only leaves a card's flag stale.
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.appReactionTime) { [weak self] in
			guard let self, self.phase == .active, self.generation == thisGeneration else {
				return
			}
			self.reread()
		}
	}

	/// Re-reads the session's windows in the background and updates their cards, keeping
	/// the session's own order and windows; then runs `then`, unless the session has ended.
	private func reread(then: @escaping (SwitcherController) -> Void = { _ in }) {
		let thisGeneration = generation
		precondition(phase == .active, "only a shown session is re-read")
		loader.load(includeWindowless: settings.showWindowlessApps, needsFresh: true) {
			[weak self] snapshot in
			guard let self, self.phase == .active, self.generation == thisGeneration else {
				return
			}
			let count = self.state.allWindows.count
			let byID = Dictionary(
				snapshot.windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
			self.state.recentOrder = self.state.recentOrder.map { byID[$0.id] ?? $0 }
			self.state.allWindows = self.state.allWindows.map { byID[$0.id] ?? $0 }
			self.state.windows = self.state.windows.map { byID[$0.id] ?? $0 }
			precondition(
				self.state.allWindows.count == count, "a re-read keeps the session's windows")
			then(self)
		}
	}

	/// Windows were tiled: once the apps have redrawn, re-read their frames (so previews
	/// take their new shapes) and capture them again.
	func windowsMoved(_ ids: [CGWindowID]) {
		let thisGeneration = generation
		precondition(Set(ids).count == ids.count, "each moved window is listed once")
		// P2 exception: this capture MAY wait a fixed time, because no event says when an app
		// has redrawn, and capturing at once gets the old shape. It MUST check that the same
		// session is still shown. A slower redraw only leaves a stale preview.
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.appReactionTime) { [weak self] in
			guard let self, self.phase == .active, self.generation == thisGeneration else {
				return
			}
			self.reread { controller in
				controller.panel.relayout()
				controller.thumbnails.capture(ids, best: false, maxAge: 0) {
					[weak controller] id, captured in
					guard let controller, controller.generation == thisGeneration else { return }
					controller.showCapture(captured, for: id)
				}
			}
		}
	}
}
