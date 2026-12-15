import CoreGraphics
import CycleCore
import Testing

/// Checks the most-recent-first order: uses beat the window server's order, closed windows
/// are forgotten, a window opened since the list was read isn't, and the table stays
/// within its limit however many windows come and go.
@Suite struct UseOrderTests {
	@Test func recentWindowsComeFirstAndWindowlessAppsLast() {
		var order = UseOrder()
		order.touch(1, at: 10)
		order.touch(2, at: 20)
		let windows = [window(9, windowless: true), window(3), window(1), window(4), window(2)]
		let sorted = order.sort(windows, zOrder: [4: 0, 3: 1])
		#expect(sorted.map(\.id) == [2, 1, 4, 3, 9])
	}

	@Test func closedWindowsAreForgotten() {
		var order = UseOrder()
		order.touch(1, at: 10)
		order.touch(2, at: 11)
		order.keep(only: [2], readAt: 12)
		#expect(!order.contains(1))
		#expect(order.contains(2))
	}

	@Test func aWindowUsedSinceTheListWasReadStays() {
		var order = UseOrder()
		order.touch(1, at: 13)
		order.keep(only: [], readAt: 12)
		#expect(order.contains(1))
	}

	@Test func theTableIsBoundedAndTheOldestGoes() {
		var order = UseOrder()
		for id in 1...UseOrder.usesMax { order.touch(CGWindowID(id), at: Double(id)) }
		#expect(order.count == UseOrder.usesMax)
		order.touch(50_000, at: 5_000)
		#expect(order.count == UseOrder.usesMax)
		#expect(!order.contains(1))
		#expect(order.contains(2))
		#expect(order.contains(50_000))
		// Using a window already in a full table pushes nothing out.
		order.touch(2, at: 6_000)
		#expect(order.contains(3))
	}

	@Test func seedingKeepsFrontToBackOrder() {
		var order = UseOrder()
		order.seed([3, 1, 2], now: 100)
		let sorted = order.sort([window(1), window(2), window(3)], zOrder: [:])
		#expect(sorted.map(\.id) == [3, 1, 2])
		order.seed((1...5_000).map { CGWindowID($0) }, now: 200)
		#expect(order.count <= UseOrder.usesMax)
	}
}
