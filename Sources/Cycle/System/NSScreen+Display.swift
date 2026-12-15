import AppKit
import CycleCore

extension NSScreen {
	var displayID: CGDirectDisplayID? {
		deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
	}

	/// The visible frame in window-server coordinates (top-left of the main screen, y down).
	var visibleFrameTopLeft: CGRect {
		let primaryHeight = NSScreen.screens.first?.frame.height ?? frame.height
		let flipped = CGRect(
			x: visibleFrame.minX, y: primaryHeight - visibleFrame.maxY,
			width: visibleFrame.width, height: visibleFrame.height)
		precondition(
			flipped.size == visibleFrame.size, "flipping moves the frame, never resizes it")
		return flipped
	}
}

extension NSScreen {
	/// A stable name for the display (its UUID), the same across restarts and however the
	/// displays are arranged.
	var displayUUID: String? {
		guard let displayID,
			// P9 exception: this call MAY return an unmanaged reference, because ColorSync
			// isn't annotated for Swift. It MUST be taken retained, exactly once: a Create
			// function hands over ownership.
			let uuid = unsafe CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue()
		else { return nil }
		let name = CFUUIDCreateString(nil, uuid) as String
		precondition(name.count == 36, "a UUID string is 36 characters")
		precondition(name.filter { $0 == "-" }.count == 4, "a UUID string has four dashes")
		return name
	}

	/// The screen showing the display named `uuid`, if it's connected.
	static func screen(uuid: String) -> NSScreen? {
		screens.first { $0.displayUUID == uuid }
	}
}
