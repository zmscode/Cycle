import CycleCore
import Testing

/// Checks how open windows are matched to remembered ones.
@Suite struct WindowMatchTests {
	let remembered = RememberedWindow(windowID: 1, bundleID: "com.a", title: "Doc")

	func matches(_ open: SwitcherWindow) -> [WindowMatch] {
		WindowMatch.allCases.filter { $0.matches(remembered, open) }
	}

	@Test func theSurestMatchesComeFirst() {
		#expect(WindowMatch.allCases == [.sameID, .sameTitle, .sameApp])
		#expect(
			matches(window(1, bundleID: "com.a", title: "Doc")) == [.sameID, .sameTitle, .sameApp])
		#expect(matches(window(2, bundleID: "com.a", title: "Doc")) == [.sameTitle, .sameApp])
		#expect(matches(window(2, bundleID: "com.a", title: "Other")) == [.sameApp])
	}

	@Test func anotherAppNeverMatches() {
		#expect(matches(window(1, bundleID: "com.b", title: "Doc")).isEmpty)
	}

	@Test(arguments: ["", "App"])
	func aLaunchPanelIsntTheAppsWindow(title: String) {
		#expect(matches(window(2, app: "App", bundleID: "com.a", title: title)).isEmpty)
	}
}
