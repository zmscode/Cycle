import Foundation

/// One app's windows in the per-app layouts, as indexes into the session's window list.
package struct SwitcherGroup: Identifiable {
	package let id: String
	package let indices: [Int]

	/// Groups windows by app, keeping each app at the position of its first window.
	package static func groups(for windows: [SwitcherWindow]) -> [SwitcherGroup] {
		var order: [String] = []
		var members: [String: [Int]] = [:]
		for (index, window) in windows.enumerated() {
			let key = groupKey(window)
			if members[key] == nil { order.append(key) }
			members[key, default: []].append(index)
		}
		precondition(order.count == members.count, "each app is one group")
		precondition(
			members.values.map(\.count).reduce(0, +) == windows.count, "every window is grouped")
		return order.map { SwitcherGroup(id: $0, indices: members[$0] ?? []) }
	}

	/// The session order the grouped layout steps through: each app's windows together.
	package static func groupedOrder(_ windows: [SwitcherWindow]) -> [SwitcherWindow] {
		groups(for: windows).flatMap { group in group.indices.map { windows[$0] } }
	}

	package static func groupKey(_ window: SwitcherWindow) -> String {
		"\(window.pid)-\(window.appName)"
	}

	package init(id: String, indices: [Int]) {
		self.id = id
		self.indices = indices
	}
}
