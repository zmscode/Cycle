import CycleCore
import Foundation
import os

/// Loads window snapshots on a background queue, one at a time (see `LoadQueue`), so rapid
/// ⌘Tab presses never pile up scans or block the keyboard tap.
@MainActor
final class WindowLoader {
	private struct Request {
		let includeWindowless: Bool
		let completion: (WindowEnumerator.Snapshot) -> Void
	}

	private let queue = DispatchQueue(label: "Cycle.windows", qos: .userInteractive)
	private var requests = LoadQueue<Request>()

	/// Reads the windows and calls `completion` on main. `needsFresh` is for a caller whose
	/// windows just changed: it won't be answered by a load that began before this call.
	func load(
		includeWindowless: Bool, needsFresh: Bool = false,
		completion: @escaping (WindowEnumerator.Snapshot) -> Void
	) {
		let request = Request(includeWindowless: includeWindowless, completion: completion)
		let (starts, dropped) = requests.add(request, needsFresh: needsFresh)
		if dropped { Logger.cycle.error("a window load is stuck; dropped the oldest request") }
		if starts { start() }
		precondition(requests.isLoading, "a load is under way")
	}

	private func start() {
		precondition(requests.isLoading, "a load has someone waiting")
		queue.async { [weak self] in
			// Always with windowless apps: requests sharing this load may differ on them.
			let snapshot = WindowEnumerator.collect(includeWindowless: true)
			DispatchQueue.main.async {
				MainActor.assumeIsolated { self?.deliver(snapshot) }
			}
		}
	}

	private func deliver(_ snapshot: WindowEnumerator.Snapshot) {
		let (ready, startsAgain) = requests.finish()
		precondition(startsAgain == requests.isLoading, "the next load is for those still waiting")
		if startsAgain { start() }
		for request in ready {
			request.completion(request.includeWindowless ? snapshot : snapshot.withoutWindowless)
		}
	}
}
