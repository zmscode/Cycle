import Foundation

/// The apps Cycle is waiting on to reopen remembered windows: which of them restore even
/// with restoring turned off (a workspace's), and how often each has been looked through.
package struct RestoreWait {
	/// The most times an app is looked through before Cycle stops waiting on it. A
	/// remembered window that was closed for good never comes back, and a browser retitles
	/// windows all day.
	package static let looksMax = 24

	/// Looks so far, for each app waited on.
	private var looks: [pid_t: Int] = [:]
	private var forced: Set<pid_t> = []

	package init() {}

	package var apps: Set<pid_t> { Set(looks.keys) }

	package func isForced(_ pid: pid_t) -> Bool { forced.contains(pid) }

	/// Waits on `pid`. Waiting again keeps its looks, and `force` sticks.
	package mutating func start(_ pid: pid_t, force: Bool) {
		precondition(pid > 0, "only a running app has windows to wait for")
		looks[pid] = looks[pid] ?? 0
		if force { forced.insert(pid) }
		precondition(forced.isSubset(of: apps), "only apps waited on are forced")
	}

	package mutating func stop(_ pid: pid_t) {
		looks[pid] = nil
		forced.remove(pid)
		precondition(forced.isSubset(of: apps), "only apps waited on are forced")
	}

	/// Every app waited on is being looked through once more.
	package mutating func look() {
		looks = looks.mapValues { min($0 + 1, Self.looksMax) }
		precondition(looks.values.allSatisfy { $0 > 0 }, "each app has been looked through")
	}

	/// The apps to stop waiting on: nothing of theirs is away, or they've been looked
	/// through often enough.
	package func finished(isAway: (pid_t) -> Bool) -> Set<pid_t> {
		let done = Set(looks.filter { $0.value >= Self.looksMax || !isAway($0.key) }.keys)
		precondition(done.isSubset(of: apps), "only apps waited on finish")
		return done
	}
}
