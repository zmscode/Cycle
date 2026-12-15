import CoreGraphics

/// Empty slots live in a window layout as placeholder ids at the very top of the window id
/// range, which real windows never reach.
package enum TilingSlot {
	/// How many slots have a placeholder: numbers 0 to 63.
	package static let slotsMax = 64

	package static func placeholder(_ slot: Int) -> CGWindowID {
		precondition((0..<slotsMax).contains(slot), "files are checked as they're read")
		return CGWindowID.max - CGWindowID(slot)
	}

	/// Refuses a slot number from a file that has no placeholder.
	package static func check(_ slot: Int) throws(LayoutProblem) {
		guard (0..<slotsMax).contains(slot) else { throw .slotOutOfRange(slot) }
	}

	package static func isPlaceholder(_ id: CGWindowID) -> Bool {
		id > CGWindowID.max - CGWindowID(slotsMax)
	}
}
