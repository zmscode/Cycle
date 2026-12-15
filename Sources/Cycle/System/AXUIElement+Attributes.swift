// P9 exception (this file): these calls MAY take pointers, because the AX C API reads and
// writes caller memory. Each pointer MUST be to a local, except an observer's refcon, which the
// caller MUST keep alive while it's registered (see TiledWindowWatcher and MRUTracker).
import ApplicationServices
import CycleCore
import os

extension AXUIElement {
	func attribute<T>(_ name: String) -> T? {
		precondition(name.hasPrefix("AX"), "accessibility attributes are named AX…")
		var value: CFTypeRef?
		guard unsafe AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success
		else {
			return nil
		}
		// Another app answers: a success can still carry no value, or the wrong type.
		return value as? T
	}

	func pointAttribute(_ name: String) -> CGPoint? {
		precondition(name.hasPrefix("AX"), "accessibility attributes are named AX…")
		var value: CFTypeRef?
		guard unsafe AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success,
			let value, CFGetTypeID(value) == AXValueGetTypeID()
		else { return nil }
		var point = CGPoint.zero
		// P7 exception: this cast MAY be forced, because a conditional cast to a CF type always
		// succeeds and checks nothing. The guard above MUST have matched the type ID.
		// swift-format-ignore: NeverForceUnwrap
		let read = unsafe AXValueGetValue(value as! AXValue, .cgPoint, &point)
		// Another app answers: a NaN or infinite position is refused, not trusted.
		guard read, point.x.isFinite, point.y.isFinite else { return nil }
		return point
	}

	func sizeAttribute(_ name: String) -> CGSize? {
		precondition(name.hasPrefix("AX"), "accessibility attributes are named AX…")
		var value: CFTypeRef?
		guard unsafe AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success,
			let value, CFGetTypeID(value) == AXValueGetTypeID()
		else { return nil }
		var size = CGSize.zero
		// P7 exception: this cast MAY be forced, because a conditional cast to a CF type always
		// succeeds and checks nothing. The guard above MUST have matched the type ID.
		// swift-format-ignore: NeverForceUnwrap
		let read = unsafe AXValueGetValue(value as! AXValue, .cgSize, &size)
		// Another app answers: a size that isn't a finite, non-negative number is refused.
		guard read, size.width.isFinite, size.height.isFinite, size.width >= 0, size.height >= 0
		else { return nil }
		return size
	}
}

/// Writes to other apps through Accessibility. Each returns whether it worked and logs why
/// when it didn't: an app may refuse, hang past the timeout, or have quit, and the caller
/// carries on either way, but the failure is never silent.
extension AXUIElement {
	/// Returns whether the app accepted `value`.
	func set(_ name: String, to value: CFTypeRef) -> Bool {
		precondition(name.hasPrefix("AX"), "accessibility attributes are named AX…")
		let result = AXUIElementSetAttributeValue(self, name as CFString, value)
		guard result == .success else {
			Logger.cycle.debug("setting \(name) failed: AXError \(result.rawValue)")
			return false
		}
		return true
	}

	/// Returns whether the app accepted `action`.
	func perform(_ action: String) -> Bool {
		precondition(action.hasPrefix("AX"), "accessibility actions are named AX…")
		let result = AXUIElementPerformAction(self, action as CFString)
		guard result == .success else {
			Logger.cycle.debug("\(action) failed: AXError \(result.rawValue)")
			return false
		}
		return true
	}

	/// The longest any one message to another app waits, unless its element is given less.
	/// The system's own default measured 1.5 s against a frozen app, and Cycle's keyboard
	/// tap waits along with the main thread.
	static let timeoutMax: Float = 0.5

	/// Applies `timeoutMax` to every element in this process. Call once, at launch.
	static func limitAllWaits() {
		precondition(timeoutMax > 0, "zero would put the system's default back")
		// Set on the system-wide element, a timeout is the whole process's default.
		AXUIElementCreateSystemWide().setTimeout(timeoutMax)
	}

	/// How long a message to this element's app may take before giving up.
	func setTimeout(_ seconds: Float) {
		precondition(seconds > 0, "a zero timeout means the system's default")
		let result = AXUIElementSetMessagingTimeout(self, seconds)
		if result != .success {
			Logger.cycle.debug("setting a timeout failed: AXError \(result.rawValue)")
		}
	}
}

extension AXObserver {
	/// Listens for `name` on `element`. Already listening counts as success.
	func add(_ name: String, on element: AXUIElement, refcon: UnsafeMutableRawPointer?) -> Bool {
		let result = unsafe AXObserverAddNotification(self, element, name as CFString, refcon)
		guard result == .success || result == .notificationAlreadyRegistered else {
			Logger.cycle.debug("observing \(name) failed: AXError \(result.rawValue)")
			return false
		}
		return true
	}

	/// Stops listening for `name`. An element that has already gone counts as success.
	func remove(_ name: String, on element: AXUIElement) -> Bool {
		let result = AXObserverRemoveNotification(self, element, name as CFString)
		guard
			result == .success || result == .invalidUIElement
				|| result == .notificationNotRegistered
		else {
			Logger.cycle.debug("unobserving \(name) failed: AXError \(result.rawValue)")
			return false
		}
		return true
	}
}
