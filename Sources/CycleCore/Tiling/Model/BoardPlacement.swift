import CoreGraphics

/// Where the tiling board's parts sit in the overlay (top-left of the screen, y down).
package struct BoardPlacement {
	/// The glass card behind everything.
	package var card: CGRect
	/// The small copy of the screen.
	package var screen: CGRect
	/// The preset chips in a row under it.
	package var chips: [PresetChip]
	/// The displays, in the header (none with a single display).
	package var displays: [DisplayChip] = []

	package init(card: CGRect, screen: CGRect, chips: [PresetChip], displays: [DisplayChip] = []) {
		self.card = card
		self.screen = screen
		self.chips = chips
		self.displays = displays
	}
}
