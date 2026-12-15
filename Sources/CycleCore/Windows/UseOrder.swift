import CoreGraphics
import Foundation

/// When each window was last used, and the most-recent-first order that gives. Closed
/// windows are dropped as each new window list arrives, and the table never holds more
/// than `usesMax`.
package struct UseOrder {
	/// The most windows remembered: more than anyone has open.
	package static let usesMax = 1_024

	private var lastUse: [CGWindowID: TimeInterval] = [:]

	package init() {}

	package var count: Int { lastUse.count }

	package func contains(_ id: CGWindowID) -> Bool { lastUse[id] != nil }

	/// Starts from the windows on screen, `frontToBack`, all used before `now`.
	package mutating func seed(_ frontToBack: [CGWindowID], now: TimeInterval) {
		for (index, id) in frontToBack.prefix(Self.usesMax).enumerated() {
			touch(id, at: now - Double(index) * 0.001 - 1)
		}
		precondition(lastUse.count <= Self.usesMax, "the uses remembered are bounded")
	}

	/// `id` was used at `time`. When the table is full, the window unused longest goes.
	package mutating func touch(_ id: CGWindowID, at time: TimeInterval) {
		precondition(time.isFinite, "a use has a time")
		if lastUse[id] == nil, lastUse.count >= Self.usesMax,
			let oldest = lastUse.min(by: { $0.value < $1.value })?.key
		{
			lastUse[oldest] = nil
		}
		lastUse[id] = time
		precondition(lastUse.count <= Self.usesMax, "the uses remembered are bounded")
	}

	/// Drops every window not in `open`, a list read at `time`. A window used since then may
	/// have opened after the list was read, so it stays.
	package mutating func keep(only open: Set<CGWindowID>, readAt time: TimeInterval) {
		let before = lastUse.count
		lastUse = lastUse.filter { open.contains($0.key) || $0.value >= time }
		precondition(lastUse.count <= before, "pruning adds nothing")
	}

	/// Most recently used first, windowless apps last; windows never used fall back to the
	/// window server's front-to-back order.
	package func sort(_ windows: [SwitcherWindow], zOrder: [CGWindowID: Int]) -> [SwitcherWindow] {
		let sorted = windows.sorted { a, b in
			if a.isWindowless != b.isWindowless { return !a.isWindowless }
			switch (lastUse[a.id], lastUse[b.id]) {
			case (let x?, let y?) where x != y: return x > y
			case (.some, nil): return true
			case (nil, .some): return false
			default: return (zOrder[a.id] ?? .max) < (zOrder[b.id] ?? .max)
			}
		}
		precondition(sorted.count == windows.count, "sorting keeps every window")
		let tail = sorted.drop { !$0.isWindowless }
		precondition(tail.allSatisfy(\.isWindowless), "windowless apps come last")
		return sorted
	}
}
