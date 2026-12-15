import CoreGraphics
import CycleCore
import RiftCore
import Testing

/// Checks the tiling store's bookkeeping: a saved layout reads back live, a window moves
/// between displays rather than being on two, closing and quitting fill or keep gaps as
/// set, a restarted app's windows bind back by id, then title, then app, and forgetting
/// and replacing let windows go.
@MainActor @Suite struct TilingStoreTests {
	let display = "display-a"
	let other = "display-b"

	func store(fillsGaps: Bool = true) -> TilingStore {
		TilingStore(remembered: [:], fillsGaps: fillsGaps)
	}

	@Test func aSavedLayoutReadsBackLive() {
		let tiling = store()
		let windows = [window(1, title: "One"), window(2, title: "Two")]
		tiling.save(evenRow([CGWindowID(1), 2]), for: display, windows: windows)
		#expect(tiling.layout(for: display)?.paneIDs == [1, 2])
		#expect(tiling.tiledWindowIDs == [1, 2])
		#expect(tiling.display(of: 2) == display)
	}

	@Test func aWindowTiledOnAnotherDisplayLeavesTheFirst() {
		let tiling = store()
		let windows = [window(1), window(2), window(3)]
		tiling.save(evenRow([CGWindowID(1), 2]), for: display, windows: windows)
		let left = tiling.save(evenRow([CGWindowID(2), 3]), for: other, windows: windows)
		#expect(left == [display])
		#expect(tiling.layout(for: display)?.paneIDs == [1])
		#expect(tiling.layout(for: other)?.paneIDs == [2, 3])
	}

	@Test func closingFillsTheGapWhenSet() {
		let tiling = store(fillsGaps: true)
		let windows = [window(1), window(2), window(3)]
		tiling.save(evenRow([CGWindowID(1), 2, 3]), for: display, windows: windows)
		#expect(tiling.windowClosed(2) == display)
		#expect(tiling.layout(for: display)?.paneIDs == [1, 3])
	}

	@Test func closingKeepsAnEmptySlotWhenNotFilling() throws {
		let tiling = store(fillsGaps: false)
		let windows = [window(1), window(2), window(3)]
		tiling.save(evenRow([CGWindowID(1), 2, 3]), for: display, windows: windows)
		_ = tiling.windowClosed(2)
		let ids = try #require(tiling.layout(for: display)?.paneIDs)
		#expect(ids.count == 3)
		#expect(TilingSlot.isPlaceholder(ids[1]))
	}

	@Test func closingAnUntiledWindowChangesNothing() {
		#expect(store().windowClosed(99) == nil)
	}

	@Test func aQuitAppsWindowsAreAwayThenBindBackById() {
		let tiling = store()
		let first = [window(1, title: "A", pid: 10), window(2, title: "B", pid: 20)]
		tiling.save(evenRow([CGWindowID(1), 2]), for: display, windows: first)
		#expect(tiling.appQuit(10) == [display])
		#expect(tiling.hasAwayWindows)
		#expect(tiling.layout(for: display)?.paneIDs == [2])
		// Relaunched: same window id comes back.
		let back = tiling.bind([window(1, title: "A", pid: 11)])
		#expect(back == [display])
		#expect(!tiling.hasAwayWindows)
		#expect(tiling.layout(for: display)?.paneIDs == [1, 2])
	}

	@Test func awayWindowsBindByTitleThenByApp() {
		let tiling = store()
		let first = [window(1, title: "Notes", pid: 10), window(2, title: "Mail", pid: 10)]
		tiling.save(evenRow([CGWindowID(1), 2]), for: display, windows: first)
		_ = tiling.appQuit(10)
		// New ids: "Mail" matches its title; the other is the same app with another title.
		let relaunched = [window(7, title: "Inbox", pid: 11), window(8, title: "Mail", pid: 11)]
		_ = tiling.bind(relaunched)
		#expect(tiling.layout(for: display)?.paneIDs == [7, 8])
	}

	@Test func dialogsAndUntitledWindowsDontBind() {
		let tiling = store()
		tiling.save(.pane(1), for: display, windows: [window(1, title: "Doc", pid: 10)])
		_ = tiling.appQuit(10)
		var dialog = window(5, title: "Doc", pid: 11)
		dialog.isDialog = true
		#expect(tiling.bind([dialog]).isEmpty)
		#expect(tiling.bind([window(6, app: "App", title: "", pid: 11)]).isEmpty)
		#expect(tiling.hasAwayWindows)
	}

	@Test func forgettingTakesTheWindowOut() {
		let tiling = store()
		tiling.save(evenRow([CGWindowID(1), 2]), for: display, windows: [window(1), window(2)])
		#expect(tiling.forget(1) == display)
		#expect(tiling.layout(for: display)?.paneIDs == [2])
		#expect(tiling.forget(1) == nil)
	}

	@Test func forgetAwayDropsOnlyAwayWindows() {
		let tiling = store()
		let windows = [window(1, pid: 10), window(2, pid: 20)]
		tiling.save(evenRow([CGWindowID(1), 2]), for: display, windows: windows)
		_ = tiling.appQuit(10)
		tiling.forgetAway()
		#expect(!tiling.hasAwayWindows)
		#expect(tiling.tree(for: display)?.paneIDs.count == 1)
	}

	@Test func replacingLetsTheOldWindowsGo() {
		let tiling = store()
		tiling.save(.pane(1), for: display, windows: [window(1)])
		let workspace = RiftLayout.pane(
			RememberedSlot.window(RememberedWindow(windowID: 9, bundleID: "b", title: "t")))
		tiling.replace(workspace, for: display)
		#expect(tiling.tiledWindowIDs.isEmpty)
		#expect(tiling.hasAwayWindows)
	}

	@Test func aWindowMovedByTheUserIsForgottenOnRead() {
		let tiling = store()
		tiling.save(.pane(1), for: display, windows: [window(1)])
		tiling.recordPlacement(1, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
		let moved = window(1, size: CGSize(width: 400, height: 300))
		#expect(tiling.layout(for: display, windows: [moved]) == nil)
	}

	@Test func aWindowTheUserMovedLeavesItsLayout() {
		let tiling = store()
		let placed = CGRect(x: 0, y: 0, width: 800, height: 600)
		tiling.save(.pane(1), for: display, windows: [window(1)])
		tiling.recordPlacement(1, frame: placed)
		// Cycle's own move, or a nudge within the tolerance, changes nothing.
		#expect(tiling.windowMoved(1, to: placed.offsetBy(dx: 5, dy: 0)) == nil)
		#expect(tiling.tiledWindowIDs == [1])
		#expect(tiling.windowMoved(1, to: placed.offsetBy(dx: 300, dy: 0)) == display)
		#expect(tiling.tiledWindowIDs.isEmpty)
	}

	@Test func aClosedWindowWentAloneOrWithItsApp() {
		let tiling = store()
		tiling.save(.pane(1), for: display, windows: [window(1, pid: 10)])
		#expect(tiling.loss(of: 1) { _ in true } == .window)
		#expect(tiling.loss(of: 1) { _ in false } == .app(10))
		// Not tiled: nothing is known of its app.
		#expect(tiling.loss(of: 99) { _ in false } == .window)
	}

	@Test func undoReportsEveryDisplayThatChanged() {
		let tiling = store()
		let other = "display-other"
		tiling.save(.pane(1), for: display, windows: [window(1, bundleID: "a", pid: 10)])
		tiling.save(.pane(2), for: other, windows: [window(2, bundleID: "b", pid: 20)])
		_ = tiling.appQuit(20)
		// Window 2 is open again, and putting `display` back finds it.
		let open = [window(1, bundleID: "a", pid: 10), window(2, bundleID: "b", pid: 21)]
		let changed = tiling.restore(tiling.tree(for: display), for: display, windows: open)
		#expect(changed == [display, other])
		#expect(tiling.layout(for: other)?.paneIDs == [2])
	}
}
