import CoreGraphics

/// Windows let go somewhere they can't land: drawn where they were dropped for a moment,
/// growing and fading, so it's plain nothing was tiled.
package struct EvaporatingDrag: Equatable {
	package let windowIDs: [CGWindowID]
	/// Where they were let go, in the overlay's coordinates.
	package let point: CGPoint
	package let serial: Int

	package init(windowIDs: [CGWindowID], point: CGPoint, serial: Int) {
		self.windowIDs = windowIDs
		self.point = point
		self.serial = serial
	}
}
