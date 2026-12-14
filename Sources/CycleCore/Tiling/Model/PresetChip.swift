import CoreGraphics

/// One preset on the board.
package struct PresetChip: Identifiable {
	package let preset: TilingPreset
	/// The chip's picture of the preset.
	package let rect: CGRect
	package var id: String { preset.id }

	package init(preset: TilingPreset, rect: CGRect) {
		self.preset = preset
		self.rect = rect
	}
}
