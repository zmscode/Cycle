import CoreGraphics
import CycleCore
import Foundation
import Synchronization

/// Runs window focusing off the main thread, in order, and only the newest request: when
/// ⌘Tab is pressed faster than apps respond, the stale switches are dropped rather than
/// replayed one after another.
final class FocusQueue: Sendable {
	private let queue = DispatchQueue(label: "Cycle.focus", qos: .userInteractive)
	private let latest = Mutex(0)

	func focus(
		_ window: SwitcherWindow, then followUp: (@Sendable (SwitcherWindow) -> Void)? = nil
	) {
		precondition(window.id != kCGNullWindowID, "a card always has an ID")
		let token = latest.withLock {
			$0 += 1
			return $0
		}
		precondition(token > 0, "tokens count up from 1")
		queue.async { [self] in
			guard latest.withLock({ $0 == token }) else { return }
			WindowActions.focus(window)
			followUp?(window)
		}
	}
}
