import AppKit
import CoreGraphics
import CycleCore

/// A session-level, head-inserted, active CGEventTap. Same shape as DockDoor's
/// `KeyMonitorHolder` (eventTap + runLoopSource + handler + isEnabled), whose tap is
/// created with `CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap,
/// kCGEventTapOptionDefault, mask, …)` at 0x1003c7164. Being at the head of the session
/// stream lets it swallow ⌘Tab before the Dock's built-in switcher sees it.
@MainActor
final class KeyboardTap {
	/// Gets every event of interest; the tap runs on the main run loop.
	weak var delegate: (any KeyboardTapDelegate)?

	private var tap: CFMachPort?
	private var source: CFRunLoopSource?

	var isRunning: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

	/// Returns whether the tap is in place; it needs the Accessibility grant.
	func start() -> Bool {
		guard tap == nil else { return true }
		precondition(source == nil, "a run loop source only exists with its tap")
		let mask: CGEventMask =
			(1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
			| (1 << CGEventType.flagsChanged.rawValue)
			// Scrolling steps through windows while the switcher is open.
			| (1 << CGEventType.scrollWheel.rawValue)
			// A right-click outside the switcher undoes the last tiling change.
			| (1 << CGEventType.rightMouseDown.rawValue)
		// P9 exception: this callback MAY use unmanaged references and a raw pointer, because
		// an event tap hands over its events and context no other way. The context is this tap,
		// unretained, so the tap MUST stay alive until `stop` has removed the run loop source.
		let callback: CGEventTapCallBack = { _, type, event, refcon in
			guard let refcon = unsafe refcon else { return unsafe Unmanaged.passUnretained(event) }
			let me = unsafe Unmanaged<KeyboardTap>.fromOpaque(refcon).takeUnretainedValue()
			// P9 exception: the event MAY skip Swift's isolation check, because Swift can't see
			// through a C callback that it stays on the main thread. The tap's source MUST be
			// on the main run loop only.
			nonisolated(unsafe) let event = event
			let consumed = MainActor.assumeIsolated { unsafe me.handle(type, event) }
			if consumed { return nil }
			return unsafe Unmanaged.passUnretained(event)
		}
		guard
			let tap = unsafe CGEvent.tapCreate(
				tap: .cgSessionEventTap,
				place: .headInsertEventTap,
				options: .defaultTap,
				eventsOfInterest: mask,
				callback: callback,
				userInfo: unsafe Unmanaged.passUnretained(self).toOpaque()
			)
		else { return false }
		self.tap = tap
		source = CFMachPortCreateRunLoopSource(nil, tap, 0)
		CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
		CGEvent.tapEnable(tap: tap, enable: true)
		precondition(source != nil, "the tap is on the main run loop")
		return true
	}

	/// Whether the tap swallows `event`.
	private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
		// The system disables slow or interrupted taps; turn it straight back on.
		if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
			if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
			return false
		}
		return delegate?.handle(type, event) ?? false
	}

	func stop() {
		precondition(tap != nil || source == nil, "a run loop source only exists with its tap")
		if let tap {
			CGEvent.tapEnable(tap: tap, enable: false)
			CFMachPortInvalidate(tap)
		}
		if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
		tap = nil
		source = nil
		precondition(!isRunning, "a stopped tap sees nothing")
	}
}

/// Decides what happens to each event the tap sees: returns true to consume it.
@MainActor
protocol KeyboardTapDelegate: AnyObject {
	func handle(_ type: CGEventType, _ event: CGEvent) -> Bool
}
