import Foundation

/// Apps that let an Accessibility call time out. Each further call to one would hold up the
/// main thread, and the keyboard tap with it, for as long again, so they're left alone for
/// a while.
package struct FrozenApps {
	/// How long an app is left alone after a call to it timed out.
	package static let restTime: TimeInterval = 5
	/// The most apps kept: far more than can time out within `restTime`.
	package static let countMax = 64

	private var until: [pid_t: TimeInterval] = [:]

	package init() {}

	/// How many apps are kept, frozen or not any more.
	package var count: Int { until.count }

	package func contains(_ pid: pid_t, at now: TimeInterval = ProcessInfo.processInfo.systemUptime)
		-> Bool
	{
		until[pid].map { now < $0 } ?? false
	}

	/// A call to `pid` timed out.
	package mutating func insert(
		_ pid: pid_t, at now: TimeInterval = ProcessInfo.processInfo.systemUptime
	) {
		precondition(pid > 0, "only a running app is called")
		until = until.filter { now < $0.value }
		guard until.count < Self.countMax else { return }
		until[pid] = now + Self.restTime
		precondition(until.count <= Self.countMax, "the apps kept are bounded")
	}
}
