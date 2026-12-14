import AppKit
import CycleCore

/// What the board's hit layer reports, in AppKit screen coordinates.
@MainActor
protocol BoardTileViewDelegate: AnyObject {
	/// The tiled window under a point, if any.
	func tile(at point: CGPoint) -> CGWindowID?
	func tileDrag(began id: CGWindowID)
	func tileDrag(movedTo point: CGPoint)
	func tileDragEnded()
	/// A tile was right-clicked: show its menu.
	func tile(_ id: CGWindowID, rightClicked event: NSEvent)
}

/// The tiling board's hit layer: an invisible view over the board that lets its tiles be
/// picked up and dragged (to move them, or off the board to untile them) and right-clicked
/// for a menu. The board itself is drawn by the click-through overlay underneath. Points
/// are reported in AppKit screen coordinates.
final class BoardTileView: NSView {
	weak var delegate: (any BoardTileViewDelegate)?

	private var pressed: (id: CGWindowID, location: CGPoint)?
	private var isDragging = false

	override var isFlipped: Bool { true }
	override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

	override func updateTrackingAreas() {
		super.updateTrackingAreas()
		trackingAreas.forEach(removeTrackingArea)
		precondition(trackingAreas.isEmpty, "old tracking areas are gone")
		addTrackingArea(
			NSTrackingArea(
				rect: bounds,
				options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
				owner: self))
		precondition(trackingAreas.count == 1, "one area tracks the whole board")
	}

	override func mouseMoved(with event: NSEvent) {
		guard !isDragging else { return }
		(delegate?.tile(at: NSEvent.mouseLocation) == nil ? NSCursor.arrow : .openHand).set()
	}

	override func mouseExited(with event: NSEvent) {
		if !isDragging { NSCursor.arrow.set() }
	}

	override func mouseDown(with event: NSEvent) {
		let location = NSEvent.mouseLocation
		pressed = delegate?.tile(at: location).map { ($0, location) }
		isDragging = false
	}

	override func mouseDragged(with event: NSEvent) {
		let location = NSEvent.mouseLocation
		precondition(Theme.Tiling.dragThreshold > 0, "a press needs to move to become a drag")
		precondition(!isDragging || pressed != nil, "a drag comes from a press")
		if isDragging {
			delegate?.tileDrag(movedTo: location)
		} else if let pressed,
			hypot(location.x - pressed.location.x, location.y - pressed.location.y)
				> Theme.Tiling.dragThreshold
		{
			isDragging = true
			NSCursor.closedHand.set()
			delegate?.tileDrag(began: pressed.id)
			delegate?.tileDrag(movedTo: location)
		}
	}

	override func mouseUp(with event: NSEvent) {
		let wasDragging = isDragging
		precondition(!wasDragging || pressed != nil, "a drag comes from a press")
		pressed = nil
		isDragging = false
		precondition(pressed == nil, "the press is over")
		if wasDragging {
			delegate?.tileDragEnded()
			NSCursor.arrow.set()
		}
	}

	override func rightMouseDown(with event: NSEvent) {
		guard let id = delegate?.tile(at: NSEvent.mouseLocation) else { return }
		delegate?.tile(id, rightClicked: event)
	}

	/// The faintest fill: a borderless window lets clicks through wherever it's fully
	/// transparent.
	override func draw(_ dirtyRect: NSRect) {
		NSColor.black.withAlphaComponent(0.01).setFill()
		dirtyRect.fill()
	}
}
