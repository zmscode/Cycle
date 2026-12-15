import AppKit
import CycleCore

enum Announcement {
	/// Has VoiceOver read `text` now, ahead of what it was saying. It can name windows, apps
	/// and displays, so it's put on one line here.
	@MainActor
	static func post(_ text: String) {
		let line = text.singleLine
		guard !line.isEmpty else { return }
		// P9 exception: this call MAY be `unsafe`, because AppKit marks the whole
		// NSAccessibility namespace so. It MUST pass only Swift values, no pointers.
		unsafe NSAccessibility.post(
			element: NSApplication.shared, notification: .announcementRequested,
			userInfo: [
				.announcement: line,
				.priority: NSAccessibilityPriorityLevel.high.rawValue,
			])
	}
}
