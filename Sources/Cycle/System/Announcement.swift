import AppKit

enum Announcement {
	/// Has VoiceOver read `text` now, ahead of what it was saying.
	@MainActor
	static func post(_ text: String) {
		precondition(!text.isEmpty, "an announcement says something")
		precondition(!text.contains("\n"), "an announcement is one line")
		// P9 exception: AppKit marks the whole NSAccessibility namespace unsafe; this call
		// passes only Swift values, no pointers.
		unsafe NSAccessibility.post(
			element: NSApplication.shared, notification: .announcementRequested,
			userInfo: [
				.announcement: text,
				.priority: NSAccessibilityPriorityLevel.high.rawValue,
			])
	}
}
