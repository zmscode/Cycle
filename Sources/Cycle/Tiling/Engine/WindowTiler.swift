import AppKit
import ApplicationServices
import CycleCore
import os

/// Where a batch of windows ended up.
struct PlacementOutcome: Sendable {
	/// Each window's frame once placed.
	var frames: [CGWindowID: CGRect] = [:]
	/// Windows that refused to move, twice, and aren't where they were sent.
	var refused: Set<CGWindowID> = []
}

/// Moves and resizes windows through Accessibility, off the main thread and in order, as
/// tiling window managers do: size, then position, then size again (so a window that
/// couldn't grow before it moved gets its full size), with the app's enhanced user
/// interface mode switched off meanwhile, since it makes some apps (Chrome, Electron
/// apps) animate or ignore frame changes.
///
/// With an animation, every window glides together in small steps; a window whose app
/// is slow to answer skips straight to its final frame rather than holding up the rest.
final class WindowTiler: Sendable {
	private let queue = DispatchQueue(label: "Cycle.tile", qos: .userInteractive)

	/// Places each window, then reports where each actually ended up, on main.
	func place(
		_ placements: [(window: SwitcherWindow, frame: CGRect)],
		animation: WindowAnimation? = nil,
		completion: @escaping @MainActor (PlacementOutcome) -> Void
	) {
		precondition(
			Set(placements.map(\.window.id)).count == placements.count, "a window goes once")
		// A screen too small for its margins and gaps leaves a slot with no room: such a
		// window stays where it is.
		let placements = placements.filter { $0.frame.width > 0 && $0.frame.height > 0 }
		queue.async {
			let moves = placements.compactMap { Move(window: $0.window, target: $0.frame) }
			if let animation, !moves.isEmpty { Self.animate(moves, animation) }
			var placed = PlacementOutcome()
			for move in moves {
				let (frame, refused) = move.finish()
				placed.frames[move.window.id] = frame
				if refused { placed.refused.insert(move.window.id) }
			}
			let outcome = placed
			DispatchQueue.main.async { MainActor.assumeIsolated { completion(outcome) } }
		}
	}

	/// Places each window without animation, and returns where each ended up.
	func place(_ placements: [(window: SwitcherWindow, frame: CGRect)]) async
		-> PlacementOutcome
	{
		await withCheckedContinuation { continuation in
			place(placements, animation: nil) { continuation.resume(returning: $0) }
		}
	}

	/// Whether a window can be tiled at all.
	static func canTile(_ window: SwitcherWindow) -> Bool {
		window.canTile
	}

	private static func animate(_ moves: [Move], _ animation: WindowAnimation) {
		precondition(animation.steps > 0, "an animation has steps")
		let interval = animation.duration / Double(animation.steps)
		precondition(interval >= 0, "steps are never negative")
		var moving = moves.filter { $0.start != nil && $0.start != $0.target }
		for step in 1..<animation.steps {
			let began = Date()
			let progress = animation.progress(atStep: step)
			moving = moving.filter { move in
				let stepBegan = Date()
				let moved = move.set(move.frame(at: progress))
				// Refusing, or too slow to keep up: it jumps to the end in `finish` instead.
				return moved && Date().timeIntervalSince(stepBegan) < interval * 1.5
			}
			if moving.isEmpty { break }
			let left = interval - Date().timeIntervalSince(began)
			if left > 0 { Thread.sleep(forTimeInterval: left) }
		}
	}
}

/// One window on its way to a frame.
private final class Move {
	let window: SwitcherWindow
	let target: CGRect
	let start: CGRect?
	private let element: AXUIElement
	private let app: AXUIElement
	private let enhanced: Bool

	init?(window: SwitcherWindow, target: CGRect) {
		guard let element = window.axElement else { return nil }
		precondition(!window.isWindowless, "only real windows move")
		precondition(target.width > 0, "a window is sent to a frame with a size")
		element.setTimeout(0.25)
		// A full-screen window has its own Space; leave it there.
		if element.attribute("AXFullScreen") ?? false { return nil }
		self.window = window
		self.target = target
		self.element = element
		if window.isAppHidden { window.app?.unhide() }
		if window.isMinimized {
			if !element.set(kAXMinimizedAttribute, to: kCFBooleanFalse) {
				Logger.cycle.error("window \(window.id) won't unminimize to be tiled")
			}
		}
		app = AXUIElementCreateApplication(window.pid)
		app.setTimeout(0.25)
		// Turned back on in `finish` only if it was on and turning it off worked.
		let isEnhanced: Bool = app.attribute("AXEnhancedUserInterface") ?? false
		enhanced = isEnhanced && app.set("AXEnhancedUserInterface", to: kCFBooleanFalse)
		if let origin = element.pointAttribute(kAXPositionAttribute),
			let size = element.sizeAttribute(kAXSizeAttribute)
		{
			start = CGRect(origin: origin, size: size)
		} else {
			start = nil
		}
	}

	func frame(at progress: Double) -> CGRect {
		guard let start else { return target }
		precondition((0...1).contains(progress), "progress runs from start to target")
		let p = CGFloat(progress)
		let frame = CGRect(
			x: start.minX + (target.minX - start.minX) * p,
			y: start.minY + (target.minY - start.minY) * p,
			width: start.width + (target.width - start.width) * p,
			height: start.height + (target.height - start.height) * p)
		precondition(
			frame.width >= min(start.width, target.width) - 1, "the width stays between ends")
		return frame
	}

	/// Moves and resizes the window. Returns whether it moved: a window of a fixed size
	/// refuses the resize and can still glide.
	func set(_ frame: CGRect) -> Bool {
		let moved = Self.set(element, position: frame.origin)
		let resized = Self.set(element, size: frame.size)
		return moved || resized
	}

	/// The final frame, firmly, then where the window actually is, and whether it refused
	/// to go there.
	func finish() -> (frame: CGRect, refused: Bool) {
		defer {
			if enhanced, !app.set("AXEnhancedUserInterface", to: kCFBooleanTrue) {
				Logger.cycle.error("pid \(self.window.pid)'s enhanced interface stays off")
			}
		}
		precondition(!Thread.isMainThread, "moves run on the tiler's queue")
		precondition(target.width > 0, "the target has a size")
		// Once more if it's refused: an app busy with the last change often takes the next.
		let moved = settle() || settle()
		guard let origin = element.pointAttribute(kAXPositionAttribute),
			let size = element.sizeAttribute(kAXSizeAttribute)
		else { return (target, !moved) }
		let slack = Theme.Tiling.movedTolerance
		let isThere =
			abs(origin.x - target.minX) <= slack && abs(origin.y - target.minY) <= slack
		if !moved, !isThere {
			Logger.cycle.error("window \(self.window.id) refused to move to its slot")
		}
		return (CGRect(origin: origin, size: size), !moved && !isThere)
	}

	/// Sends the final frame; returns whether the window took its position. A refused size
	/// shows in the frame read back, which is checked against the slot (see `TilingFit`).
	private func settle() -> Bool {
		let grew = Self.set(element, size: target.size)
		let moved = Self.set(element, position: target.origin)
		let resized = Self.set(element, size: target.size)
		if !resized {
			Logger.cycle.debug("window \(self.window.id) kept its size (first try: \(grew))")
		}
		return moved
	}

	private static func set(_ ax: AXUIElement, size: CGSize) -> Bool {
		var size = size
		// P9 exception: this call MAY take a raw pointer, because `AXValueCreate` has no other
		// form. It MUST point to a local of the type named in the first argument, which is
		// copied.
		guard let value = unsafe AXValueCreate(.cgSize, &size) else { return false }
		return ax.set(kAXSizeAttribute, to: value)
	}

	private static func set(_ ax: AXUIElement, position: CGPoint) -> Bool {
		var position = position
		// P9 exception: this call MAY take a raw pointer, because `AXValueCreate` has no other
		// form. It MUST point to a local of the type named in the first argument, which is
		// copied.
		guard let value = unsafe AXValueCreate(.cgPoint, &position) else { return false }
		return ax.set(kAXPositionAttribute, to: value)
	}
}
