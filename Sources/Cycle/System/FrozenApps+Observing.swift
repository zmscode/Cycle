import ApplicationServices
import CycleCore
import Foundation

/// Observer calls that stop asking an app after its first timeout.
extension FrozenApps {
	/// Listens for `name`, unless `pid` is frozen. Returns whether it's listened for.
	mutating func add(
		_ name: String, to observer: AXObserver, of pid: pid_t, on element: AXUIElement,
		refcon: UnsafeMutableRawPointer?
	) -> Bool {
		guard !contains(pid) else { return false }
		return timed(pid) { unsafe observer.add(name, on: element, refcon: refcon) }
	}

	/// Stops listening for `name`, unless `pid` is frozen. Returns whether it's stopped.
	mutating func remove(
		_ name: String, from observer: AXObserver, of pid: pid_t, on element: AXUIElement
	) -> Bool {
		guard !contains(pid) else { return false }
		return timed(pid) { observer.remove(name, on: element) }
	}

	/// Runs `call`. A failure that took most of the time allowed was the app not answering;
	/// a quick one (an app still launching) was an answer.
	private mutating func timed(_ pid: pid_t, _ call: () -> Bool) -> Bool {
		let start = ProcessInfo.processInfo.systemUptime
		let worked = call()
		let took = ProcessInfo.processInfo.systemUptime - start
		precondition(took >= 0, "uptime never goes back")
		if !worked, took >= TimeInterval(AXUIElement.timeoutMax) / 2 { insert(pid) }
		return worked
	}
}
