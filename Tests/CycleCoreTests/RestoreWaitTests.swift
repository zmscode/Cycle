import CycleCore
import Testing

/// Checks how long Cycle waits on an app to reopen its windows: until none is away, or
/// until it has been looked through `looksMax` times.
@Suite struct RestoreWaitTests {
	@Test func anAppWithNothingAwayIsFinished() {
		var wait = RestoreWait()
		wait.start(10, force: false)
		wait.start(20, force: false)
		#expect(wait.finished { $0 == 20 } == [10])
	}

	@Test func waitingEndsAfterTheMostLooks() {
		var wait = RestoreWait()
		wait.start(10, force: false)
		for _ in 1..<RestoreWait.looksMax { wait.look() }
		#expect(wait.finished { _ in true }.isEmpty)
		wait.look()
		#expect(wait.finished { _ in true } == [10])
	}

	@Test func startingAgainKeepsLooksAndForce() {
		var wait = RestoreWait()
		wait.start(10, force: true)
		for _ in 0..<RestoreWait.looksMax { wait.look() }
		wait.start(10, force: false)
		#expect(wait.isForced(10))
		#expect(wait.finished { _ in true } == [10])
	}

	@Test func stoppingForgetsTheApp() {
		var wait = RestoreWait()
		wait.start(10, force: true)
		wait.stop(10)
		#expect(wait.apps.isEmpty)
		#expect(!wait.isForced(10))
	}
}
