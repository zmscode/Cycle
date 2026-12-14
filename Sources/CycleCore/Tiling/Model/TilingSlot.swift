import CoreGraphics

/// Empty slots live in a window layout as placeholder ids at the very top of the window id
/// range, which real windows never reach.
package enum TilingSlot {
	package static func placeholder(_ slot: Int) -> CGWindowID { CGWindowID.max - CGWindowID(slot) }

	package static func isPlaceholder(_ id: CGWindowID) -> Bool { id > CGWindowID.max - 64 }
}
