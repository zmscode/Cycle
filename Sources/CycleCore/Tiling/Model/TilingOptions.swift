import Foundation

/// The tiling settings a board lays windows out with, read from `cycle.config` by the app
/// and passed in, so the model never reads settings itself.
package struct TilingOptions: Equatable, Sendable {
	/// The space allowed around and between windows, well past what the sliders offer.
	package static let spacingRange = 0.0...200.0

	/// Space around the tiled area, inside the screen's visible area.
	package let margin: Double
	/// Space between tiled windows.
	package let gap: Double
	/// The main window's share of the width in Main + Stack and Centre.
	package let mainShare: Double

	/// Values from the config file are clamped here, since the file can hold anything.
	package init(margin: Double, gap: Double, mainShare: Double) {
		self.margin = Self.spacing(margin)
		self.gap = Self.spacing(gap)
		self.mainShare = mainShare.isFinite ? min(max(mainShare, 0.3), 0.8) : 0.5
		precondition(Self.spacingRange.contains(self.margin), "the margin is clamped")
		precondition((0.3...0.8).contains(self.mainShare), "the main share is clamped")
	}

	private static func spacing(_ points: Double) -> Double {
		guard points.isFinite else { return 0 }
		return min(max(points, spacingRange.lowerBound), spacingRange.upperBound)
	}
}
