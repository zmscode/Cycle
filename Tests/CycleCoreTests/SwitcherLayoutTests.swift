import CoreGraphics
import CycleCore
import Testing

/// Checks the switcher's sizing: `flow` breaks rows at the limits (empty, one, exactly
/// full, one past full, wider than the row), and a whole layout places every window once
/// within the room it's given, with previews on and off.
@Suite struct SwitcherLayoutTests {
	@Test func flowOfNothingIsNoRows() {
		#expect(SwitcherLayout.flow([], spacing: 10, available: 100).isEmpty)
	}

	@Test func flowOfOneIsOneRow() {
		#expect(SwitcherLayout.flow([50], spacing: 10, available: 100) == [[0]])
	}

	@Test func flowExactlyFullStaysOnOneRow() {
		#expect(SwitcherLayout.flow([45, 45], spacing: 10, available: 100) == [[0, 1]])
	}

	@Test func flowOnePastFullWraps() {
		#expect(SwitcherLayout.flow([45, 46], spacing: 10, available: 100) == [[0], [1]])
	}

	@Test func anItemWiderThanTheRowGetsItsOwnRow() {
		#expect(
			SwitcherLayout.flow([10, 500, 10], spacing: 10, available: 100) == [[0], [1], [2]])
	}

	@Test(arguments: [SwitcherStyle.grid, .grouped, .list], [true, false])
	func everyWindowIsPlacedOnceWithinTheRoom(style: SwitcherStyle, previews: Bool) {
		let windows = (1...14).map {
			window(CGWindowID($0), app: "App \($0 % 4)", pid: pid_t(100 + $0 % 4))
		}
		let room = CGSize(width: 1400, height: 800)
		let layout = SwitcherLayout.metrics(
			for: windows, style: style, maxSize: room, showsSearchBar: false,
			showsPreviews: previews)
		#expect(layout.fullSize.width <= room.width)
		#expect(layout.fullSize.height <= room.height)
		let placed = layout.navigationRows(windowCount: windows.count).flatMap { $0 }.map(\.index)
		#expect(placed.sorted() == Array(windows.indices))
	}

	@Test func noWindowsIsAnEmptyLayout() {
		let layout = SwitcherLayout.metrics(
			for: [], style: .grid, maxSize: CGSize(width: 800, height: 600),
			showsSearchBar: false, showsPreviews: true)
		#expect(layout.rows.isEmpty)
		#expect(layout.navigationRows(windowCount: 0).isEmpty)
	}

	@Test func groupsKeepEachAppTogetherInFirstSeenOrder() {
		let windows = [
			window(1, app: "A", pid: 1), window(2, app: "B", pid: 2),
			window(3, app: "A", pid: 1),
		]
		let groups = SwitcherGroup.groups(for: windows)
		#expect(groups.map(\.indices) == [[0, 2], [1]])
	}
}
