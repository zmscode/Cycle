import CycleCore
import SwiftUI

/// The overlay's content: the tiling board, and the dragged window under the pointer.
struct TilingOverlayView: View {
	let state: SwitcherState
	/// Windows let go where they couldn't land have faded out (by the drop's serial).
	var onEvaporated: (Int) -> Void = { _ in }

	@Environment(\.accessibilityReduceMotion) private var reduceMotion

	var body: some View {
		ZStack(alignment: .topLeading) {
			if let drag = state.drag {
				TilingBoardCard(board: drag.board, drag: drag, state: state)
				DraggedWindowStack(
					// The window picked up in front, the others fanned behind it.
					windows: ([drag.windowID] + drag.windowIDs.filter { $0 != drag.windowID })
						.compactMap { id in state.windows.first { $0.id == id } },
					images: state.images, isOverTarget: drag.target != nil
				)
				// Over a target it shrinks and moves off to the lower right, so the slot
				// under the pointer stays in sight.
				.position(ghostCentre(for: drag))
				.animation(reduceMotion ? nil : Theme.Motion.fade, value: drag.target == nil)
			} else if let board = state.board {
				TilingBoardCard(board: board, drag: nil, state: state)
			}
			if let evaporating = state.evaporating {
				EvaporatingStack(
					windows: evaporating.windowIDs.compactMap { id in
						state.windows.first { $0.id == id }
					},
					images: state.images,
					onGone: { onEvaporated(evaporating.serial) }
				)
				.id(evaporating.serial)
				.position(evaporating.point)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
		.environment(\.colorScheme, .dark)
		.environment(\.showsPreviews, state.showsPreviews)
	}

	/// Centred on the pointer while carried; aside, its top-left corner just below and
	/// right of the pointer.
	private func ghostCentre(for drag: WindowDrag) -> CGPoint {
		guard drag.target != nil,
			let window = state.windows.first(where: { $0.id == drag.windowID })
		else { return drag.pointer }
		let size = DraggedWindowGhost.size(of: window, isOverTarget: true)
		let gap = Theme.Tiling.ghostAsideGap
		precondition(gap >= 0, "the ghost sits beside the pointer, not under it")
		precondition(size.width > 0, "the ghost has a size")
		return CGPoint(
			x: drag.pointer.x + gap + size.width / 2, y: drag.pointer.y + gap + size.height / 2)
	}
}
