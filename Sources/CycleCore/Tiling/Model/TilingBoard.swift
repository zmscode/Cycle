import CoreGraphics
import RiftCore

/// One screen's tiling layout and its scaled-down picture under the switcher. The layout is
/// a Rift tree of window ids (with placeholder ids for empty preset slots); Rift lays it out
/// in the screen's visible area and classifies the pointer into drop zones, the same way
/// Rift panes are dragged onto one another.
///
/// Real frames are in window-server coordinates (top-left origin, y down), which is what
/// both Rift and the Accessibility position attribute use.
package struct TilingBoard {
	package var layout: RiftLayout<CGWindowID>?
	/// The screen's visible area (no menu bar or Dock).
	package let visible: CGRect
	/// `visible` inside the margin: where tiles go.
	package let tileArea: CGRect
	package let placement: BoardPlacement
	package let metrics: RiftMetrics
	package let mainShare: Double

	package init(
		layout: RiftLayout<CGWindowID>?, visible: CGRect, placement: BoardPlacement,
		displayScale: CGFloat, options: TilingOptions
	) {
		precondition(displayScale > 0, "a display has pixels")
		self.layout = layout
		self.visible = visible
		self.placement = placement
		// On a small screen a wide margin gives way, so there's always room for tiles.
		tileArea = visible.insetBy(
			dx: min(options.margin, visible.width / 4),
			dy: min(options.margin, visible.height / 4))
		metrics = RiftMetrics(
			dividerThickness: options.gap,
			minimumPaneSize: Theme.Tiling.minimumTileSize, displayScale: displayScale)
		mainShare = options.mainShare
		precondition(tileArea.width <= visible.width, "the margin only shrinks the tiling area")
	}

	/// The small copy of the screen, in the overlay's coordinates; it pictures `visible`.
	package var rect: CGRect { placement.screen }

	private var scale: CGFloat { visible.width > 0 ? rect.width / visible.width : 1 }

	/// The layout on screen: frames and dividers.
	package var geometry: RiftGeometry<CGWindowID>? {
		layout?.geometry(in: tileArea, metrics: metrics)
	}

	/// Every slot's frame on screen, empty preset slots included.
	package var allFrames: [CGWindowID: CGRect] { frames(of: layout) }

	/// Every slot's frame on screen in `layout`.
	package func frames(of layout: RiftLayout<CGWindowID>?) -> [CGWindowID: CGRect] {
		layout?.geometry(in: tileArea, metrics: metrics).paneFrames ?? [:]
	}

	/// Every tiled window's frame on screen.
	package var frames: [CGWindowID: CGRect] {
		allFrames.filter { !TilingSlot.isPlaceholder($0.key) }
	}

	/// Each of `windows` tiled on this board, with the frame it goes to.
	package func placements(of windows: [SwitcherWindow])
		-> [(window: SwitcherWindow, frame: CGRect)]
	{
		let byID = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
		let frames = frames
		let placements = frames.compactMap { id, frame in
			byID[id].map { (window: $0, frame: frame) }
		}
		precondition(placements.count <= frames.count, "only tiled windows are placed")
		precondition(
			placements.allSatisfy { !TilingSlot.isPlaceholder($0.window.id) }, "no empty slot")
		return placements
	}

	/// A real frame on the board.
	package func toBoard(_ frame: CGRect) -> CGRect {
		precondition(scale >= 0, "the board is never mirrored")
		let board = CGRect(
			x: rect.minX + (frame.minX - visible.minX) * scale,
			y: rect.minY + (frame.minY - visible.minY) * scale,
			width: frame.width * scale, height: frame.height * scale)
		precondition(scale.isFinite, "the board pictures a screen with a width")
		return board
	}

	package func toScreen(_ point: CGPoint) -> CGPoint {
		CGPoint(
			x: visible.minX + (point.x - rect.minX) / scale,
			y: visible.minY + (point.y - rect.minY) / scale)
	}

	/// A preset's slots drawn in `rect` (a chip, or the settings panel's icons).
	package static func chipFrames(_ preset: TilingPreset, in rect: CGRect, mainShare: Double)
		-> [Int: CGRect]
	{
		let slots = preset.layout(mainShare: mainShare)
		let metrics = RiftMetrics(dividerThickness: Theme.Tiling.chipGap, minimumPaneSize: .zero)
		let frames = slots.geometry(in: rect, metrics: metrics).paneFrames
		precondition(frames.count == slots.paneIDs.count, "every slot is drawn")
		precondition(frames.values.allSatisfy { $0.width <= rect.width }, "slots stay in the chip")
		return frames
	}
}
