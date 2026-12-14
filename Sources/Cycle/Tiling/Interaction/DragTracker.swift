import AppKit
import CycleCore

/// Hears about presses, right-clicks and drags in the switcher panel.
@MainActor
protocol DragTrackerDelegate: AnyObject {
	/// The card under the pointer when the button went down, if it can be dragged.
	func dragCandidate() -> CGWindowID?
	/// Whether an event belongs to the switcher panel (not settings or the gear).
	func isSwitcherWindow(_ window: NSWindow?) -> Bool
	/// A new press: forget any click a previous drag left to be ignored.
	func pressed()
	/// A right-click on the switcher panel.
	func rightClicked(_ event: NSEvent)
	func dragBegan(_ id: CGWindowID)
	func dragMoved(to location: CGPoint)
	func dragEnded()
}

/// Watches the mouse in the switcher panel for a card being picked up: held for a moment,
/// or pressed and moved. Once picked up it reports every movement and the release. The
/// events still reach the cards, so a quick click keeps switching windows; the controller
/// ignores the click that ends a drag.
@MainActor
final class DragTracker {
	weak var delegate: (any DragTrackerDelegate)?

	private var monitor: Any?
	private var pressed: (id: CGWindowID, location: CGPoint)?
	private var holdWork: DispatchWorkItem?
	private(set) var isDragging = false

	func start() {
		guard monitor == nil else { return }
		precondition(delegate != nil, "someone hears the drags")
		monitor = NSEvent.addLocalMonitorForEvents(matching: [
			.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown,
		]) { [weak self] event in
			MainActor.assumeIsolated { self?.handle(event) }
			return event
		}
		precondition(monitor != nil, "the monitor is running")
	}

	func stop() {
		if let monitor { NSEvent.removeMonitor(monitor) }
		monitor = nil
		reset()
	}

	/// Drops the current press or drag without reporting its end.
	func reset() {
		holdWork?.cancel()
		holdWork = nil
		pressed = nil
		isDragging = false
		precondition(pressed == nil, "no press is held")
		precondition(holdWork == nil, "no hold is pending")
	}

	private func handle(_ event: NSEvent) {
		guard let delegate else { return }
		let location = NSEvent.mouseLocation
		precondition(monitor != nil, "events arrive only while tracking")
		switch event.type {
		case .rightMouseDown:
			if !isDragging, delegate.isSwitcherWindow(event.window) { delegate.rightClicked(event) }
		case .leftMouseDown:
			reset()
			delegate.pressed()
			guard delegate.isSwitcherWindow(event.window), let id = delegate.dragCandidate()
			else { return }
			pressed = (id, location)
			precondition(!isDragging, "a press starts before any drag")
			let work = DispatchWorkItem { [weak self] in
				MainActor.assumeIsolated { self?.begin(at: location) }
			}
			holdWork = work
			DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Tiling.holdDelay, execute: work)
		case .leftMouseDragged:
			if isDragging {
				delegate.dragMoved(to: location)
			} else if let pressed,
				hypot(location.x - pressed.location.x, location.y - pressed.location.y)
					> Theme.Tiling.dragThreshold
			{
				begin(at: location)
			}
		case .leftMouseUp:
			let wasDragging = isDragging
			reset()
			if wasDragging { delegate.dragEnded() }
		default:
			break
		}
	}

	private func begin(at location: CGPoint) {
		guard let pressed, !isDragging else { return }
		holdWork?.cancel()
		holdWork = nil
		isDragging = true
		precondition(holdWork == nil, "the hold is over once dragging")
		delegate?.dragBegan(pressed.id)
		delegate?.dragMoved(to: location)
		precondition(isDragging || self.pressed == nil, "a drag runs until reset")
	}
}
