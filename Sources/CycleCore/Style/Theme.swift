import CoreGraphics
import Foundation

/// Shared sizes and timings for the switcher and setup window, so every view
/// draws from one set of values.
package enum Theme {
	package enum Panel {
		package static let radius: CGFloat = 30
		package static let padding: CGFloat = 16
		package static let spacing: CGFloat = 6
		package static let searchHeight: CGFloat = 44
		/// With nothing typed there's no top row at all.
		package static let compactHeaderHeight: CGFloat = 0
		package static let minWidth: CGFloat = 420
		/// How much the rest of the screen darkens while the switcher is open.
		package static let dimOpacity: CGFloat = 0.18
	}

	package enum Card {
		/// Padding between the selection plate's edge and the thumbnail.
		package static let inset: CGFloat = 10
		package static let plateRadius: CGFloat = 20
		package static let labelGap: CGFloat = 8
		package static let labelHeight: CGFloat = 36
		package static let thumbAspect: CGFloat = 1.6
		/// A preview fits a box this many times wider than it is tall.
		package static let boxAspect: CGFloat = 1.9
		/// Window aspect ratios are kept within these, so very thin windows stay legible.
		package static let minAspect: CGFloat = 0.45
		package static let maxAspect: CGFloat = 2.6
		/// Size relative to the largest window: (area ratio) ^ scaleCurve, at least minScale.
		package static let scaleCurve: CGFloat = 0.2
		package static let minScale: CGFloat = 0.75
		package static let windowlessScale: CGFloat = 0.7
		/// A card is never narrower than this, so its label stays readable.
		/// Wide enough for the header row: controls, icon and a readable name.
		package static let minSlotWidth: CGFloat = 214
		package static let maxThumbHeight: CGFloat = 150
		package static let minThumbHeight: CGFloat = 96
		package static let iconSize: CGFloat = 18
		/// With previews off, a grid card is the app's icon over the window's title.
		package static let iconCardIcon: CGFloat = 56
		package static let iconCardWidth: CGFloat = 132
		/// The controls row above the icon, kept even while the controls are hidden so
		/// nothing moves when they appear.
		package static let iconCardControls: CGFloat = 22
		/// Concentric with the plate: its radius minus the inset.
		package static var thumbRadius: CGFloat { plateRadius - inset }
	}

	package enum List {
		package static let rowHeight: CGFloat = 52
		package static let iconSize: CGFloat = 34
		package static let maxVisibleRows = 9
		package static let listWidth: CGFloat = 440
		package static let previewWidth: CGFloat = 400
		package static let minHeight: CGFloat = 320
		/// Room in the detail pane for the title, app name and key hints under the preview.
		package static let previewChrome: CGFloat = 150
	}

	package enum Group {
		package static let padding: CGFloat = 10
		package static let radius: CGFloat = 26
		package static let headerHeight: CGFloat = 40
		package static let headerGap: CGFloat = 4
		package static let iconSize: CGFloat = 40
		package static let tileSpacing: CGFloat = 4
		package static let labelHeight: CGFloat = 22
		package static let maxThumbHeight: CGFloat = 120
		package static let minThumbHeight: CGFloat = 80
		package static let minWidth: CGFloat = 200
		/// With previews off, each window in a group is a title row this wide.
		package static let iconTileWidth: CGFloat = 224
	}

	/// The floating settings button, just left of the switcher.
	package enum Gear {
		package static let diameter: CGFloat = 40
		/// Space between the button and the switcher's left edge.
		package static let gap: CGFloat = 10
	}

	/// Drag-to-tile: the board under the switcher and the frames it gives windows.
	package enum Tiling {
		/// Space between tiled windows, and between them and the screen's edge.
		package static let gap: CGFloat = 10
		package static let minimumTileSize = CGSize(width: 240, height: 160)
		/// Holding a card this long (or dragging it) picks it up.
		package static let holdDelay: TimeInterval = 0.22
		package static let dragThreshold: CGFloat = 5
		package static let boardWidth: CGFloat = 420
		package static let boardPadding: CGFloat = 12
		package static let boardHeaderHeight: CGFloat = 22
		package static let boardRadius: CGFloat = 24
		package static let tileRadius: CGFloat = 6
		/// Space between the switcher and the board.
		package static let boardOffset: CGFloat = 16
		/// The pointer still counts as on the board this far outside it.
		package static let boardSlack: CGFloat = 24
		/// Near the screen's edge (this fraction of its shorter side), a drop goes along the
		/// whole edge rather than beside one window.
		package static let outerBand: CGFloat = 0.05
		/// A tiled window moved or resized by more than this is no longer tiled.
		package static let movedTolerance: CGFloat = 24
		package static let ghostWidth: CGFloat = 150
		/// How wide the board's divider grips are to grab.
		package static let boardGripThickness: CGFloat = 12
		/// Over a drop target the ghost shrinks to this share of its size, its top-left
		/// corner this far down and right of the pointer, clear of the slot being aimed at.
		package static let ghostAsideScale: CGFloat = 0.4
		package static let ghostAsideGap: CGFloat = 14
		/// Preset chips under the board.
		package static let chipMaxWidth: CGFloat = 64
		/// Presets past those that fit at this width are left off the board.
		package static let chipMinWidth: CGFloat = 8
		package static let chipSpacing: CGFloat = 10
		package static let chipsGap: CGFloat = 12
		package static let chipLabelHeight: CGFloat = 18
		/// Space between slots in a preset's small picture.
		package static let chipGap: CGFloat = 2
		/// The displays in the board's header, while there's more than one.
		package static let displayChipHeight: CGFloat = 18
		/// A window this much bigger than its slot (a share of the slot) gets room made for
		/// it; a bigger one is outlined on the board instead.
		package static let fitTolerance: CGFloat = 0.15
		/// How long windows dropped where they can't land take to fade away.
		package static let evaporateDuration: TimeInterval = 0.25
		/// Resting on a display chip this long mid-drag switches the board to it.
		package static let displayDwell: TimeInterval = 0.4
	}

	package enum Controls {
		package static let diameter: CGFloat = 12
		package static let spacing: CGFloat = 4
	}
}
