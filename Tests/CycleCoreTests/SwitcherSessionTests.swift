import CycleCore
import Foundation
import Testing

/// Checks a session's steps: what's remembered while the list loads, when a lost modifier
/// release commits, and how scrolling turns into steps.
@Suite struct SwitcherSessionTests {
	func begun(backward: Bool = false) -> SwitcherSession {
		var session = SwitcherSession()
		session.begin(backward: backward, modifier: .command, mode: .onKeyRelease)
		return session
	}

	@Test(arguments: [
		(false, 0, 1), (false, 2, 3), (false, 9, 2), (false, -2, 3), (true, 0, 3), (true, 1, 0),
	])
	func stepsTakenWhileLoadingApplyOnArrival(backward: Bool, steps: Int, selected: Int) {
		var session = begun(backward: backward)
		let answer1 = session.stepWhileLoading(steps)
		#expect(answer1)
		let answer2 = session.loaded(count: 4)
		#expect(answer2 == selected)
		#expect(session.phase == .active)
		let answer3 = session.stepWhileLoading(1)
		#expect(!answer3)
	}

	@Test func theOnlyWindowIsSelected() {
		var session = begun()
		let answer1 = session.loaded(count: 1)
		#expect(answer1 == 0)
	}

	@Test func lettingGoWhileLoadingGivesTheKeysBack() {
		var session = begun()
		#expect(session.ownsKeyboard)
		session.commitWhenLoaded()
		#expect(!session.ownsKeyboard)
		#expect(session.commitsWhenLoaded)
		session.begin(backward: false, modifier: .option, mode: .onConfirmation)
		#expect(!session.commitsWhenLoaded)
		#expect(session.ownsKeyboard)
	}

	@Test func thePanelWaitsForTheList() {
		var session = begun()
		let answer1 = session.delayPassed()
		#expect(!answer1)
		#expect(session.presentsWhenLoaded)
		_ = session.loaded(count: 2)
		let answer2 = session.delayPassed()
		#expect(answer2)
		session.end()
		let answer3 = session.delayPassed()
		#expect(!answer3)
		#expect(!session.presentsWhenLoaded)
	}

	@Test func aSessionEndingChangesTheGeneration() {
		var session = begun()
		let first = session.generation
		session.end()
		#expect(session.generation > first)
	}

	@Test func onlyTwoReleasedChecksInARowCommit() {
		var session = begun()
		let answer1 = session.checkedModifier(isUp: true)
		#expect(!answer1)
		let answer2 = session.checkedModifier(isUp: false)
		#expect(!answer2)
		let answer3 = session.checkedModifier(isUp: true)
		#expect(!answer3)
		let answer4 = session.checkedModifier(isUp: true)
		#expect(answer4)
	}

	@Test func scrollingAddsUpToSteps() {
		var session = begun()
		let answer1 = session.scroll(points: -40, isMomentum: false, isStart: true)
		#expect(answer1 == 0)
		let answer2 = session.scroll(points: -40, isMomentum: false, isStart: false)
		#expect(answer2 == 1)
		// 20 points are left over; a new gesture forgets them.
		let answer3 = session.scroll(points: -40, isMomentum: false, isStart: true)
		#expect(answer3 == 0)
		let answer4 = session.scroll(points: 170, isMomentum: false, isStart: false)
		#expect(answer4 == -2)
		let answer5 = session.scroll(points: 100, isMomentum: true, isStart: true)
		#expect(answer5 == 0)
	}

	@Test(arguments: [1e12, -1e12, .infinity, .nan])
	func aWildScrollIsBounded(points: Double) {
		var session = begun()
		let steps = session.scroll(points: points, isMomentum: false, isStart: true)
		#expect(abs(steps) <= SwitcherSession.scrollStepsMax)
		let answer1 = session.scroll(points: 0, isMomentum: false, isStart: false)
		#expect(answer1 == 0)
	}

	@Test func theWheelStepsNoFasterThanItsInterval() {
		var session = begun()
		let now = Date()
		let answer1 = session.wheelTurned(at: now)
		#expect(answer1)
		let answer2 = session.wheelTurned(at: now.addingTimeInterval(0.05))
		#expect(!answer2)
		let answer3 = session.wheelTurned(at: now.addingTimeInterval(0.2))
		#expect(answer3)
	}
}
