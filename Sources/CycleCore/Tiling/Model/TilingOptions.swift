import Foundation

/// The tiling settings a board lays windows out with, read from `cycle.config` by the app
/// and passed in, so the model never reads settings itself.
package struct TilingOptions: Equatable, Sendable {
	/// Space around the tiled area, inside the screen's visible area.
	package let margin: Double
	/// Space between tiled windows.
	package let gap: Double
	/// The main window's share of the width in Main + Stack and Centre.
	package let mainShare: Double

	/// Values from the config file are clamped here, since the file can hold anything.
	package init(margin: Double, gap: Double, mainShare: Double) {
		self.margin = margin.isFinite ? max(margin, 0) : 0
		self.gap = gap.isFinite ? max(gap, 0) : 0
		self.mainShare = mainShare.isFinite ? min(max(mainShare, 0.3), 0.8) : 0.5
		precondition(self.margin >= 0, "a margin is never negative")
		precondition((0.3...0.8).contains(self.mainShare), "the main share is clamped")
	}
}
