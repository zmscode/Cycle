import Foundation

/// Where a switcher session is, from ⌘Tab to the switch, and the key presses, scrolling
/// and modifier checks counted along the way. It changes only through its methods, so each
/// step of a session is in one place; the controller does what they answer.
package struct SwitcherSession {
	/// `loading` is between ⌘Tab and the window list arriving from the background scan;
	/// key presses then are remembered and applied when it lands.
	package enum Phase { case idle, loading, active }

	/// Points of trackpad scroll per window step; momentum after lifting the fingers
	/// counts for less than a fifth, so a flick glides to a stop instead of racing ahead.
	package static let scrollStepDistance = 60.0
	package static let momentumWeight = 0.15
	/// The most steps one scroll event takes, however far it says it went.
	package static let scrollStepsMax = 32
	/// A mouse wheel moves at most one window per this long, so a quick spin doesn't skip.
	package static let wheelStepInterval: TimeInterval = 0.11
	/// Checks in a row that must find the modifier up (0.2 s), so a momentary misreading of
	/// its state can't end a session early.
	package static let releasedChecksNeeded = 2

	package private(set) var phase: Phase = .idle
	/// Counts sessions starting and ending, so late answers to an earlier one are ignored.
	package private(set) var generation = 0
	package private(set) var modifier: InitializerModifier = .command
	package private(set) var mode: ActivationMode = .onKeyRelease
	/// The modifier was released (or Return pressed) while loading: switch on arrival.
	package private(set) var commitsWhenLoaded = false
	/// The panel's delay passed while loading: show it on arrival.
	package private(set) var presentsWhenLoaded = false
	private var startsBackward = false
	/// Steps taken while the list was loading.
	private var pendingSteps = 0
	private var releasedChecks = 0
	/// Trackpad scrolling accumulated toward the next step.
	private var scrollRemainder = 0.0
	private var lastWheelStep = Date.distantPast

	package init() {}

	/// True while the session takes the keyboard's keys.
	package var ownsKeyboard: Bool {
		phase == .active || (phase == .loading && !commitsWhenLoaded)
	}

	package mutating func begin(
		backward: Bool, modifier: InitializerModifier, mode: ActivationMode
	) {
		generation += 1
		phase = .loading
		self.modifier = modifier
		self.mode = mode
		commitsWhenLoaded = false
		presentsWhenLoaded = false
		startsBackward = backward
		pendingSteps = 0
		releasedChecks = 0
		scrollRemainder = 0
		precondition(ownsKeyboard, "a new session takes the keys")
		precondition(generation > 0, "the first session is generation 1")
	}

	package mutating func end() {
		generation += 1
		phase = .idle
		commitsWhenLoaded = false
		presentsWhenLoaded = false
		precondition(!ownsKeyboard, "keys go back to the user")
	}

	/// The list arrived with `count` windows. Returns which to select: the next one (the
	/// current window is first), or the last when going back, then any steps taken since.
	package mutating func loaded(count: Int) -> Int {
		precondition(phase == .loading, "a list answers a session that's waiting for it")
		precondition(count > 0, "a session with no windows ends instead")
		phase = .active
		let start = startsBackward ? count - 1 : min(1, count - 1)
		return ((start + pendingSteps) % count + count) % count
	}

	/// The panel's delay is over. Returns whether to show it now; while the list is loading
	/// it's shown on arrival.
	package mutating func delayPassed() -> Bool {
		if phase == .loading { presentsWhenLoaded = true }
		return phase == .active
	}

	/// Takes a step to apply when the list arrives; false when it already has.
	package mutating func stepWhileLoading(_ delta: Int) -> Bool {
		guard phase == .loading else { return false }
		pendingSteps += delta
		return true
	}

	/// Switch as soon as the list arrives; until then keys are the user's again.
	package mutating func commitWhenLoaded() {
		precondition(phase == .loading, "with the list there, the switch is made at once")
		commitsWhenLoaded = true
		precondition(!ownsKeyboard, "keys go back to the user while the list loads")
	}

	/// The session stays open until Return, a click or Escape.
	package mutating func holdOpen() {
		precondition(phase == .active, "only a shown session is held open")
		mode = .onConfirmation
	}

	/// Counts a check of the modifier. Returns whether it has been up long enough to commit.
	package mutating func checkedModifier(isUp: Bool) -> Bool {
		releasedChecks = isUp && ownsKeyboard ? releasedChecks + 1 : 0
		precondition(releasedChecks >= 0, "checks count up from zero")
		return releasedChecks >= Self.releasedChecksNeeded
	}

	/// Trackpad scrolling by `points`. Returns the steps to take: positive for the next
	/// window, negative for the previous. A new gesture (`isStart`) begins from zero rather
	/// than finishing the last one's leftover.
	package mutating func scroll(points: Double, isMomentum: Bool, isStart: Bool) -> Int {
		if isStart { scrollRemainder = 0 }
		guard points.isFinite else { return 0 }
		let limit = Self.scrollStepDistance * Double(Self.scrollStepsMax)
		let moved = scrollRemainder + points * (isMomentum ? Self.momentumWeight : 1)
		let total = min(max(moved, -limit), limit)
		let steps = (total / Self.scrollStepDistance).rounded(.towardZero)
		scrollRemainder = total - steps * Self.scrollStepDistance
		precondition(abs(scrollRemainder) < Self.scrollStepDistance, "whole steps are taken")
		precondition(abs(steps) <= Double(Self.scrollStepsMax), "an event's steps are bounded")
		// Scrolling down, for the next window, is negative.
		return -Int(steps)
	}

	/// A mouse wheel's notch at `now`. Returns whether it takes a step.
	package mutating func wheelTurned(at now: Date) -> Bool {
		scrollRemainder = 0
		guard now.timeIntervalSince(lastWheelStep) >= Self.wheelStepInterval else { return false }
		lastWheelStep = now
		return true
	}
}
