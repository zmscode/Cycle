import AppKit
import CycleCore

/// The System Settings window, read from the window server.
struct SystemSettingsWindow {
	let windowNumber: CGWindowID
	/// In AppKit (bottom-left origin) screen coordinates.
	let frame: CGRect

	static func find() -> SystemSettingsWindow? {
		guard
			let settings = NSRunningApplication.runningApplications(
				withBundleIdentifier: "com.apple.systempreferences"
			).first
		else { return nil }
		let windows = WindowServer.windows([.optionOnScreenOnly, .excludeDesktopElements])
		let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
		let candidates = windows.compactMap { window -> SystemSettingsWindow? in
			guard window.pid == settings.processIdentifier, window.layer == 0,
				let cg = window.bounds, cg.width > 300, cg.height > 300
			else { return nil }
			let frame = CGRect(
				x: cg.minX, y: primaryHeight - cg.maxY, width: cg.width, height: cg.height)
			return SystemSettingsWindow(windowNumber: window.id, frame: frame)
		}
		precondition(
			candidates.allSatisfy { $0.windowNumber != kCGNullWindowID }, "real windows only")
		precondition(candidates.allSatisfy { $0.frame.width > 300 }, "small panels are skipped")
		// Front-to-back order: the first is the one the user sees.
		return candidates.first
	}
}
