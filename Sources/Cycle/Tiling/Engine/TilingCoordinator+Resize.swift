import AppKit
import CycleCore
import RiftCore

/// Divider drags: the windows on both sides follow the pointer live (each move waits for
/// the last to land rather than queueing), and letting go saves the layout.
extension TilingCoordinator {
	/// Starts dragging `splitID` on `display` from `pointer` (window-server coordinates).
	func beginResize(display: String, splitID: UUID, pointer: CGPoint) {
		guard resize == nil, let screen = NSScreen.screen(uuid: display),
			let layout = store.layout(for: display),
			let session = DividerResize(
				display: display, screen: screen, layout: layout, splitID: splitID,
				pointer: pointer, options: settings.tilingOptions)
		else { return }
		precondition(layout.paneIDs.count >= 2, "a layout with a divider has two windows")
		resize = session
		loader.load(includeWindowless: false) { [weak self] snapshot in
			MainActor.assumeIsolated { self?.resize?.windows = snapshot.windows }
		}
	}

	func moveResize(to pointer: CGPoint) {
		guard var session = resize else { return }
		precondition(pointer.x.isFinite, "the pointer is somewhere")
		if session.move(to: pointer) {
			Haptics.aligned(if: settings.haptics)
		}
		resize = session
		precondition(session.board.layout != nil, "a drag keeps its layout")
		delegate?.layoutChanged(session.display, session.board.layout)
		showDividers(for: session.display, layout: session.board.layout)
		placeLive(session.board)
	}

	/// Saves the drag: the grip was let go, or went away (the switcher closed, or its split
	/// did). The layout may have changed meanwhile (a window closed, an undo), so the dragged
	/// dividers are moved on the layout as it is now.
	func endResize() {
		guard let session = resize else { return }
		resize = nil
		pendingLive = nil
		let display = session.display
		let current = store.layout(for: display)
		precondition(resize == nil, "the drag is over")
		// The display isn't laid out any more.
		guard let current else { return refreshDividersSoon() }
		let layout = session.applied(to: current)
		precondition(layout.paneIDs == current.paneIDs, "a divider drag moves no window")
		// Nothing moved: no change to undo.
		if layout != current {
			record(display, label: "Resize")
			_ = store.save(layout, for: display, windows: session.windows ?? [])
		}
		delegate?.layoutChanged(display, store.layout(for: display))
		if let windows = session.windows, let board = board(for: display)?.board {
			place(board, windows: windows, animated: false)
		} else {
			retileSoon([display])
		}
	}

	/// Double-click on a divider: back to an even split.
	func resetDivider(display: String, splitID: UUID) {
		guard resize == nil, let layout = store.layout(for: display),
			let even = layout.settingPosition(0.5, ofSplit: splitID), even != layout,
			let screen = NSScreen.screen(uuid: display)
		else { return }
		precondition(even.paneIDs == layout.paneIDs, "evening up moves no window")
		precondition(resize == nil, "not mid-drag")
		apply(
			even,
			on: TilingBoard.offscreen(on: screen, layout: even, options: settings.tilingOptions),
			screen: screen,
			windows: [], label: "Resize")
		retileSoon([display])
	}

	/// Places `board`'s windows straight away, without animation; while one placement is
	/// running the newest waits, and older ones are dropped.
	private func placeLive(_ board: TilingBoard) {
		pendingLive = board
		guard !isPlacingLive else { return }
		isPlacingLive = true
		Task { @MainActor [weak self] in await self?.placeWaitingBoards() }
	}

	/// Places the newest waiting board, one placement at a time, until none waits. The
	/// rounds are bounded; a board still waiting after them goes with the next drag step.
	private func placeWaitingBoards() async {
		precondition(isPlacingLive, "one placing loop runs at a time")
		for _ in 0..<Self.liveRoundsMax {
			guard let windows = resize?.windows else {
				pendingLive = nil
				break
			}
			guard let board = pendingLive else { break }
			pendingLive = nil
			let placements = board.placements(of: windows)
			precondition(placements.count <= windows.count, "only open windows are placed")
			// A window that wouldn't move is checked, and outlined, by the drop's own placement.
			let number = store.startPlacing(placements.map(\.window.id))
			let outcome = await tiler.place(placements)
			for (id, frame) in outcome.frames {
				store.recordPlacement(id, frame: frame, from: number)
			}
		}
		isPlacingLive = false
	}

	/// The most placements one drag runs back to back before it waits for the next step.
	private static let liveRoundsMax = 1_000
}
