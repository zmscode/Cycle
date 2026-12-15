/// How an open window is recognised as a remembered one, surest first.
package enum WindowMatch: CaseIterable {
	/// The same window: Cycle restarted, the app didn't.
	case sameID
	case sameTitle
	case sameApp

	package func matches(_ remembered: RememberedWindow, _ open: SwitcherWindow) -> Bool {
		guard remembered.bundleID == open.bundleID else { return false }
		return switch self {
		case .sameID: remembered.windowID == open.id
		case .sameTitle: remembered.title == open.title
		// Only for windows with a title of their own: an untitled window, or one named just
		// for the app, is usually a launch panel or splash screen.
		case .sameApp: !open.title.isEmpty && open.title != open.appName
		}
	}
}
