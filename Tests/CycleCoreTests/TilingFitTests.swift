import CoreGraphics
import CycleCore
import RiftCore
import Testing

/// Checks how windows that don't fit their slot are handled, on two halves of a 1600-wide
/// screen: rounding is ignored, a small overrun gets room, a large one or a second one is
/// too big, a window that wouldn't move is too big, and sizes learnt are used next time.
@Suite struct TilingFitTests {
	let halves = board(evenRow([CGWindowID(1), 2]))
	let windows = [window(1, bundleID: "a"), window(2, bundleID: "b")]

	/// Window 1's slot, `extra` points wider.
	func placed(extra: CGFloat) -> [CGWindowID: CGRect] {
		[1: CGRect(x: 0, y: 0, width: 800 + extra, height: 1000)]
	}

	@Test func roundingIsAFit() {
		var fit = TilingFit()
		let check = fit.check(
			placed(extra: 6), refused: [], on: halves, windows: windows, mayRetry: true)
		#expect(check.fitting == [1])
		#expect(fit.minimumSizes.isEmpty)
	}

	@Test func aSmallOverrunGetsRoom() throws {
		var fit = TilingFit()
		let check = fit.check(
			placed(extra: 80), refused: [], on: halves, windows: windows, mayRetry: true)
		#expect(check.needs == [1: CGSize(width: 880, height: 0)])
		let layout = try #require(TilingFit.making(room: check.needs, on: halves))
		#expect(abs((frames(layout)[1]?.width ?? 0) - 880) < 1)
		#expect(layout.paneIDs == [1, 2])
	}

	@Test func aLargeOverrunIsTooBig() {
		var fit = TilingFit()
		let check = fit.check(
			placed(extra: 400), refused: [], on: halves, windows: windows, mayRetry: true)
		#expect(check.tooBig == [1])
		#expect(check.needs.isEmpty)
	}

	@Test func aSecondOverrunIsTooBig() {
		var fit = TilingFit()
		let check = fit.check(
			placed(extra: 80), refused: [], on: halves, windows: windows, mayRetry: false)
		#expect(check.tooBig == [1])
	}

	@Test func aWindowThatWouldntMoveIsOutlinedAndTeachesNothing() {
		var fit = TilingFit()
		let check = fit.check(
			placed(extra: 80), refused: [1], on: halves, windows: windows, mayRetry: true)
		#expect(check.tooBig == [1])
		#expect(check.needs.isEmpty)
		#expect(fit.minimumSizes.isEmpty)
	}

	@Test func sizesLearntAreUsedNextTime() throws {
		var fit = TilingFit()
		#expect(fit.fitted(halves, windows: windows) == nil)
		_ = fit.check(placed(extra: 80), refused: [], on: halves, windows: windows, mayRetry: true)
		let layout = try #require(fit.fitted(halves, windows: windows))
		#expect(abs((frames(layout)[1]?.width ?? 0) - 880) < 1)
	}

	@Test func theSizesKeptAreBounded() {
		var fit = TilingFit()
		for number in 0...TilingFit.minimumSizesMax {
			let app = [window(1, bundleID: "app-\(number)")]
			_ = fit.check(placed(extra: 80), refused: [], on: halves, windows: app, mayRetry: true)
		}
		#expect(fit.minimumSizes.count == TilingFit.minimumSizesMax)
	}

	@Test func onlyOpenWindowsArePlaced() {
		let placements = board(evenRow([CGWindowID(1), 2, TilingSlot.placeholder(0)]))
			.placements(of: [window(1), window(7)])
		#expect(placements.map(\.window.id) == [1])
	}
}
