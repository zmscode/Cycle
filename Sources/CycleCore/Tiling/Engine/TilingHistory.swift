/// The recent tiling changes, newest last, for undo. Past its limit the oldest go.
package struct TilingHistory {
	/// Deep enough to unwind a whole session's rearranging.
	package static let limit = 100

	private var changes: [TilingChange] = []

	package init() {}

	package var isEmpty: Bool { changes.isEmpty }
	package var count: Int { changes.count }

	/// What undo would put back ("Thirds", "Resize"), if anything.
	package var label: String? { changes.last?.label }

	package mutating func record(_ change: TilingChange) {
		precondition(!change.label.isEmpty, "every change is named in the menu")
		changes.append(change)
		if changes.count > Self.limit { changes.removeFirst() }
		precondition(changes.count <= Self.limit, "the history is bounded")
	}

	/// Takes the newest change off, to undo it.
	package mutating func removeLast() -> TilingChange? { changes.popLast() }
}
