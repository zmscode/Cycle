import AppKit
import CycleCore
import RiftCore

/// The tiling board during a session: whenever the switcher's screen has a tiled layout
/// the board shows under the switcher, with grips on its dividers to resize the windows.
/// Picking up a window uses the same board to drop it on. A right-click outside the
/// switcher undoes the last tiling change.
extension SwitcherController: TilingCoordinatorDelegate {
	func windowsPlaced(_ ids: [CGWindowID]) { windowsMoved(ids) }

	func unfitChanged(_ unfit: Set<CGWindowID>) { state.unfitIDs = unfit }

	func layoutsNotSaved() {
		hasUnreportedSaveFailure = true
		if isActive, panelFrame != nil { reportSaveFailure() }
	}

	/// Says once, per failure, that the layouts are only in memory.
	func reportSaveFailure() {
		precondition(hasUnreportedSaveFailure, "there's a failure to report")
		precondition(isActive, "notices show during a session")
		hasUnreportedSaveFailure = false
		showNotice("Layouts couldn't be saved to disk", offersUndo: false)
	}

	/// Wires the board's grips and layout updates. Called once.
	func setUpBoard() {
		precondition(tiling.delegate == nil, "the board is wired once")
		tiling.delegate = self
		boardDividers.delegate = self
		precondition(boardDividers.delegate === self, "board grips resize windows")
	}

	/// Shows the board under the switcher if its screen has a tiled layout (or moves it,
	/// when the switcher has changed size), else hides it.
	func showBoard() {
		guard isActive, state.drag == nil, let frame = panelFrame, let screen = panelScreen,
			let layout = tiling.layout(for: screen, windows: state.recentOrder)
		else { return hideBoard() }
		let placement = tilingOverlay.show(
			on: screen, below: frame, presets: settings.tilingPresets)
		state.board = TilingBoard(
			layout: layout, visible: screen.visibleFrameTopLeft, placement: placement,
			displayScale: screen.backingScaleFactor, options: settings.tilingOptions)
		state.unfitIDs = tiling.unfit
		precondition(state.board?.layout == layout, "the board shows the screen's layout")
		precondition(
			state.board?.rect == placement.screen, "the board sits where the overlay put it")
		showBoardTiles()
		showBoardDividers()
	}

	func hideBoard() {
		state.board = nil
		boardDividers.hideAll()
		hideBoardTiles()
		precondition(state.board == nil, "the board is gone")
		if state.drag == nil { tilingOverlay.hide() }
		precondition(state.drag != nil || state.board == nil, "nothing is left on the overlay")
	}

	/// Grips on the board's dividers (not while a window is being dragged over it).
	func showBoardDividers() {
		guard state.drag == nil, let board = state.board, let screen = panelScreen,
			let display = screen.displayUUID
		else { return boardDividers.hideAll() }
		precondition(Theme.Tiling.boardGripThickness > 0, "board grips can be grabbed")
		let items = (board.geometry?.dividers ?? []).map { divider in
			let line = board.toBoard(divider.line)
			let rect = Self.widened(line, axis: divider.axis, to: Theme.Tiling.boardGripThickness)
			return DividerHandleItem(
				display: display, splitID: divider.splitID, axis: divider.axis,
				frame: tilingOverlay.global(rect))
		}
		precondition(items.allSatisfy { $0.display == display }, "grips for the switcher's screen")
		boardDividers.show(items)
	}

	/// A display's layout changed (a drop, a divider drag, a window closing, undo).
	func layoutChanged(_ display: String, _ layout: RiftLayout<CGWindowID>?) {
		guard isActive, panelScreen?.displayUUID == display else { return }
		guard let layout else { return hideBoard() }
		guard var board = state.board else { return showBoard() }
		precondition(!display.isEmpty, "a display has an ID")
		board.layout = layout
		state.board = board
		precondition(state.board?.layout == layout, "the board follows the layout")
		showBoardDividers()
	}

	/// A grip's pointer (window-server coordinates on the board) on the real screen.
	private func realPoint(fromBoard pointer: CGPoint) -> CGPoint? {
		guard let board = state.board else { return nil }
		return board.toScreen(tilingOverlay.local(windowServer: pointer))
	}

	/// `rect` grown across `axis` to at least `thickness`, keeping its centre.
	private static func widened(_ rect: CGRect, axis: RiftAxis, to thickness: CGFloat) -> CGRect {
		let horizontal = axis == .horizontal
		let grow = max(0, thickness - (horizontal ? rect.width : rect.height)) / 2
		let wide = horizontal ? rect.insetBy(dx: -grow, dy: 0) : rect.insetBy(dx: 0, dy: -grow)
		precondition(abs(wide.midX - rect.midX) < 0.5, "widening keeps the centre")
		precondition(
			(horizontal ? wide.width : wide.height) >= thickness - 0.5, "it's thick enough")
		return wide
	}

	/// The tiled layout of the screen under the pointer, as preset slots numbered from 0
	/// (for the preset editor's "This Screen").
	func currentPresetLayout() -> RiftLayout<Int>? {
		guard let layout = tiling.layout(for: SwitcherPanel.screenUnderPointer(), windows: [])
		else { return nil }
		let ids = layout.paneIDs
		precondition(Set(ids).count == ids.count, "a window is in a layout once")
		let number = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
		let slots = layout.mapPanes { number[$0] ?? 0 }
		precondition(slots.paneIDs == Array(ids.indices), "slots are numbered in order")
		return slots
	}

	// MARK: Undo

	/// A right-click during a session, at `point` (window-server coordinates). Outside
	/// Cycle's own panels it undoes the last tiling change and is swallowed (so the app
	/// underneath doesn't open a menu); returns whether it was.
	func rightClicked(at point: CGPoint) -> Bool {
		guard isActive else { return false }
		let height = NSScreen.screens.first?.frame.height ?? 0
		let appKit = CGPoint(x: point.x, y: height - point.y)
		precondition(height > 0, "there's a main screen to measure from")
		if let frame = panelFrame, frame.contains(appKit) { return false }
		// The board's tiles have a menu of their own.
		if isOnBoard(appKit) { return false }
		if settingsPanel.isVisible, settingsPanel.frame?.contains(appKit) == true { return false }
		// Off by default: a right-click normally belongs to the app under the pointer.
		guard settings.tilingRightClickUndo else { return false }
		precondition(!isOnBoard(appKit), "the board's own right-clicks open its menu")
		undoTiling()
		return true
	}
}

/// The board's grips resize the real windows: their pointer is mapped onto the screen.
extension SwitcherController: DividerHandlesDelegate {
	func dividerBegan(_ item: DividerHandleItem, at pointer: CGPoint) {
		guard let real = realPoint(fromBoard: pointer) else { return }
		tiling.beginResize(display: item.display, splitID: item.splitID, pointer: real)
	}

	func dividerMoved(to pointer: CGPoint) {
		guard let real = realPoint(fromBoard: pointer) else { return }
		tiling.moveResize(to: real)
	}

	func dividerEnded() { tiling.endResize() }

	func dividerReset(_ item: DividerHandleItem) {
		tiling.resetDivider(display: item.display, splitID: item.splitID)
	}
}
