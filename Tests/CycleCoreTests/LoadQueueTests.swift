import CycleCore
import Testing

/// Checks who shares a window load, who waits for the next, and that the wait is bounded.
@Suite struct LoadQueueTests {
	@Test func requestsDuringALoadShareIt() {
		var queue = LoadQueue<Int>()
		let answer1 = queue.add(1, needsFresh: false).starts
		#expect(answer1)
		let answer2 = queue.add(2, needsFresh: false).starts
		#expect(!answer2)
		let (ready, startsAgain) = queue.finish()
		#expect(ready == [1, 2])
		#expect(!startsAgain)
		#expect(!queue.isLoading)
	}

	@Test func aFreshRequestWaitsForTheNextLoad() {
		var queue = LoadQueue<Int>()
		_ = queue.add(1, needsFresh: false)
		let answer1 = queue.add(2, needsFresh: true).starts
		#expect(!answer1)
		let first = queue.finish()
		#expect(first.ready == [1])
		#expect(first.startsAgain)
		// The second load is under way: it can be shared.
		let answer2 = queue.add(3, needsFresh: false).starts
		#expect(!answer2)
		let second = queue.finish()
		#expect(second.ready == [2, 3])
		#expect(!second.startsAgain)
	}

	@Test func aFreshRequestWithNothingLoadingStartsOne() {
		var queue = LoadQueue<Int>()
		let answer1 = queue.add(1, needsFresh: true).starts
		#expect(answer1)
		let answer2 = queue.finish().ready
		#expect(answer2 == [1])
	}

	@Test(arguments: [false, true])
	func aStuckLoadDropsTheOldest(needsFresh: Bool) {
		var queue = LoadQueue<Int>()
		let count = LoadQueue<Int>.waitersMax * 2
		let drops = (0..<count).filter { queue.add($0, needsFresh: needsFresh).dropped }.count
		#expect(drops == count - LoadQueue<Int>.waitersMax)
		let first = queue.finish()
		let rest = first.startsAgain ? queue.finish().ready : []
		#expect(first.ready + rest == Array(drops..<count))
	}
}
