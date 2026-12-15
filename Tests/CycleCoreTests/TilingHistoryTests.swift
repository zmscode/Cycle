import CycleCore
import Testing

/// Checks the undo history: newest first, and bounded.
@Suite struct TilingHistoryTests {
	@Test func theNewestChangeIsUndoneFirst() {
		var history = TilingHistory()
		#expect(history.isEmpty && history.label == nil)
		history.record(TilingChange(display: "a", before: nil, label: "Halves"))
		history.record(TilingChange(display: "b", before: nil, label: "Thirds"))
		#expect(history.label == "Thirds")
		#expect(history.removeLast()?.display == "b")
		#expect(history.label == "Halves")
		#expect(history.removeLast()?.display == "a")
		#expect(history.removeLast() == nil)
	}

	@Test func theOldestChangesGoPastTheLimit() {
		var history = TilingHistory()
		for i in 0..<TilingHistory.limit + 5 {
			history.record(TilingChange(display: "a", before: nil, label: "\(i)"))
		}
		#expect(history.count == TilingHistory.limit)
		var last: String?
		for _ in 0..<TilingHistory.limit { last = history.removeLast()?.label }
		#expect(last == "5")
	}
}
