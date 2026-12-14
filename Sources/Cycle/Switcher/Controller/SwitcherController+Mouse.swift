import AppKit
import CycleCore

/// Hover and clicks from the panel's cards.
extension SwitcherController {
	/// Hover only selects once the pointer has actually moved since the panel appeared,
	/// so a resting pointer doesn't steal the keyboard selection.
	func hover(_ id: CGWindowID) {
		precondition(id != 0, "window 0 means no window")
		pointerWindowID = id
		// Mid-drag the highlight stays on the dragged window.
		guard state.drag == nil else { return }
		guard let start = mouseSelectionInitialLocation else {
			state.selectedID = id
			return
		}
		let now = NSEvent.mouseLocation
		if hypot(now.x - start.x, now.y - start.y) > 4 {
			mouseSelectionInitialLocation = nil
			state.selectedID = id
		}
		precondition(pointerWindowID == id, "the pointer is over the hovered card")
	}

	func hoverEnded(_ id: CGWindowID) {
		if pointerWindowID == id { pointerWindowID = nil }
	}

	func click(_ id: CGWindowID) {
		if ignoresNextClick {
			ignoresNextClick = false
			return
		}
		precondition(id != 0, "window 0 means no window")
		state.selectedID = id
		commit()
		precondition(phase != .active, "a click ends the session")
	}
}
