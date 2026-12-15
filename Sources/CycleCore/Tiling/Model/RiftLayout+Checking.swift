import Foundation
import RiftCore

/// What's wrong with a layout read from a file. Files can be edited by hand, and a layout
/// with any of these can't be shown.
package enum LayoutProblem: Error, Equatable {
	/// An empty slot's number has no placeholder ID.
	case slotOutOfRange(Int)
	/// The same window or slot is in it twice.
	case repeatedPane
	/// Two splits share an ID.
	case repeatedSplit
	/// A split's position isn't from 0 to 1.
	case badPosition
	/// A workspace that lays out no display.
	case noDisplays
	/// A workspace with the same window on two displays.
	case repeatedWindow
}

extension RiftLayout where PaneID == RememberedSlot {
	package func check() throws(LayoutProblem) {
		try checkShape()
		for case .empty(let slot) in paneIDs { try TilingSlot.check(slot) }
	}
}

extension RiftLayout where PaneID == Int {
	package func check() throws(LayoutProblem) {
		try checkShape()
		for slot in paneIDs { try TilingSlot.check(slot) }
	}
}

extension RiftLayout {
	private func checkShape() throws(LayoutProblem) {
		switch validationIssues.first {
		case nil: return
		case .duplicatePane: throw .repeatedPane
		case .duplicateSplit: throw .repeatedSplit
		case .invalidPosition: throw .badPosition
		}
	}

	/// The same layout with new split IDs: a preset or workspace used on two displays would
	/// otherwise give both the same ones, and each divider's grip is found by its split's.
	package func withNewSplitIDs() -> RiftLayout {
		var result = self
		for id in splitIDs {
			let renamed = result.replacing(.split(id)) { node in
				guard case .split(var split) = node else { return node }
				split.id = UUID()
				return .split(split)
			}
			result = renamed ?? result
		}
		precondition(result.paneIDs == paneIDs, "renaming splits moves no pane")
		precondition(Set(result.splitIDs).isDisjoint(with: splitIDs), "every split is renamed")
		return result
	}
}
