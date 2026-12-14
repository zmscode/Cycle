import AppKit

/// The tiling board's hit layer: an invisible view over the board that lets its tiles be
/// picked up and dragged (to move them, or off the board to untile them) and right-clicked
/// for a menu. The board itself is drawn by the click-through overlay underneath. Points
/// are reported in AppKit screen coordinates.
final class BoardTileView: NSView {
	/// The tiled window under a point, if any.
	var tileAt: (CGPoint) -> CGWindowID? = { _ in nil }
	var onBegin: ((CGWindowID) -> Void)?
	var onMove: ((CGPoint) -> Void)?
	var onEnd: (() -> Void)?
	/// A tile was right-clicked: show its menu.
	var onRightClick: ((CGWindowID, NSEvent) -> Void)?

	private var pressed: (id: CGWindowID, location: CGPoint)?
	private var isDragging = false

	override var isFlipped: Bool { true }
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		trackingAreas.forEach(removeTrackingArea)
		assert(trackingAreas.isEmpty, "old tracking areas are gone")
		addTrackingArea(
			NSTrackingArea(
				rect: bounds,
				options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
				owner: self))
		assert(trackingAreas.count == 1, "one area tracks the whole board")
	}

	override func mouseMoved(with event: NSEvent) {
		guard !isDragging else { return }
		(tileAt(NSEvent.mouseLocation) == nil ? NSCursor.arrow : .openHand).set()
	}

	override func mouseExited(with event: NSEvent) {
		if !isDragging { NSCursor.arrow.set() }
	}

	override func mouseDown(with event: NSEvent) {
		let location = NSEvent.mouseLocation
		pressed = tileAt(location).map { ($0, location) }
		isDragging = false
	}

	override func mouseDragged(with event: NSEvent) {
		let location = NSEvent.mouseLocation
		assert(Theme.Tiling.dragThreshold > 0, "a press needs to move to become a drag")
		assert(!isDragging || pressed != nil, "a drag comes from a press")
		if isDragging {
			onMove?(location)
		} else if let pressed,
			hypot(location.x - pressed.location.x, location.y - pressed.location.y)
				> Theme.Tiling.dragThreshold
		{
			isDragging = true
			NSCursor.closedHand.set()
			onBegin?(pressed.id)
			onMove?(location)
		}
	}

	override func mouseUp(with event: NSEvent) {
		let wasDragging = isDragging
		assert(!wasDragging || pressed != nil, "a drag comes from a press")
		pressed = nil
		isDragging = false
		assert(pressed == nil, "the press is over")
		if wasDragging {
			onEnd?()
			NSCursor.arrow.set()
		}
	}

	override func rightMouseDown(with event: NSEvent) {
		guard let id = tileAt(NSEvent.mouseLocation) else { return }
		onRightClick?(id, event)
	}

	/// The faintest fill: a borderless window lets clicks through wherever it's fully
	/// transparent.
	override func draw(_ dirtyRect: NSRect) {
		NSColor.black.withAlphaComponent(0.01).setFill()
		dirtyRect.fill()
	}
}
