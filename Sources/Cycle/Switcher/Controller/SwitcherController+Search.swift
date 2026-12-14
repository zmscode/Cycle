import AppKit
import CycleCore

/// Type-to-filter.
extension SwitcherController {
	func setQuery(_ query: String) {
		guard phase == .active else { return }
		state.searchQuery = query
		state.windows =
			query.isEmpty
			? state.allWindows
			: state.allWindows.filter { Self.matches(query, $0.appName + " " + $0.title) }
		if !state.windows.contains(where: { $0.id == state.selectedID }) {
			state.selectedID = state.windows.first?.id
		}
		precondition(state.windows.count <= state.allWindows.count, "a filter never adds windows")
		precondition(state.windows.isEmpty || state.selected != nil, "a match is always selected")
		panel.relayout()
		// The switcher changed size: the board moves with it.
		if state.board != nil { showBoard() }
	}

	/// Case-insensitive subsequence match, so "chfig" finds "Chrome — Fig & Fennel".
	static func matches(_ query: String, _ text: String) -> Bool {
		var remaining = Substring(query.lowercased().filter { !$0.isWhitespace })
		precondition(
			!remaining.contains(where: \.isWhitespace), "spaces in the query match anything")
		for ch in text.lowercased() where ch == remaining.first {
			remaining = remaining.dropFirst()
			if remaining.isEmpty { return true }
		}
		precondition(
			!remaining.isEmpty || query.allSatisfy(\.isWhitespace), "a full match returns early")
		return remaining.isEmpty
	}
}
