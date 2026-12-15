/// Who is waiting for a window list, one load at a time. Requests that arrive during a
/// load share its result instead of adding work; one that must see a change made since the
/// load began waits for the next.
package struct LoadQueue<Waiter> {
	/// The most requests waiting at once. Loads take milliseconds, so this many means one is
	/// stuck; the oldest request, the least likely to still matter, is then dropped.
	package static var waitersMax: Int { 64 }

	package private(set) var isLoading = false
	/// Waiting for the load under way.
	private var current: [Waiter] = []
	/// Waiting for the one after it.
	private var next: [Waiter] = []

	package init() {}

	/// Adds `waiter`. `starts` is whether to start a load now; `dropped` is whether an older
	/// request gave up its place.
	package mutating func add(_ waiter: Waiter, needsFresh: Bool) -> (starts: Bool, dropped: Bool) {
		let isFull = current.count + next.count >= Self.waitersMax
		if isFull {
			if current.isEmpty { next.removeFirst() } else { current.removeFirst() }
		}
		let starts = !isLoading
		if starts || !needsFresh { current.append(waiter) } else { next.append(waiter) }
		isLoading = true
		precondition(current.count + next.count <= Self.waitersMax, "the wait is bounded")
		precondition(!starts || next.isEmpty, "with no load under way, nobody waits for the next")
		return (starts, isFull)
	}

	/// The load under way is done. Returns who waited for it; `startsAgain` is whether to
	/// start another for those who came later.
	package mutating func finish() -> (ready: [Waiter], startsAgain: Bool) {
		precondition(isLoading, "a result answers a load")
		let ready = current
		current = next
		next = []
		isLoading = !current.isEmpty
		return (ready, isLoading)
	}
}
