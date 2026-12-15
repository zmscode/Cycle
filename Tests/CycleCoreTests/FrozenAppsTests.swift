import CycleCore
import Darwin
import Testing

/// Checks that an app that timed out is left alone for a while, and that the list of them
/// is bounded.
@Suite struct FrozenAppsTests {
	@Test func anAppIsLeftAloneForAWhile() {
		var frozen = FrozenApps()
		#expect(!frozen.contains(1, at: 10))
		frozen.insert(1, at: 10)
		#expect(frozen.contains(1, at: 10))
		#expect(!frozen.contains(2, at: 10))
		#expect(!frozen.contains(1, at: 10 + FrozenApps.restTime))
	}

	@Test func theListIsBounded() {
		var frozen = FrozenApps()
		for pid in 1...pid_t(FrozenApps.countMax * 2) { frozen.insert(pid, at: 0) }
		#expect(frozen.count == FrozenApps.countMax)
		frozen.insert(1, at: 100)
		#expect(frozen.count == 1)
	}
}
