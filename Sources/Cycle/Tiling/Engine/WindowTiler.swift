import AppKit
import ApplicationServices
import CycleCore

/// Moves and resizes windows through Accessibility, off the main thread and in order, as
/// tiling window managers do: size, then position, then size again (so a window that
/// couldn't grow before it moved gets its full size), with the app's enhanced user
/// interface mode switched off meanwhile, since it makes some apps (Chrome, Electron
/// apps) animate or ignore frame changes.
///
/// With an animation, every window glides together in small steps; a window whose app
/// is slow to answer skips straight to its final frame rather than holding up the rest.
final class WindowTiler: @unchecked Sendable {
	private let queue = DispatchQueue(label: "Cycle.tile", qos: .userInteractive)

	/// Places each window, then reports where each actually ended up, on main.
	func place(
		_ placements: [(window: SwitcherWindow, frame: CGRect)],
		animation: WindowAnimation? = nil,
		completion: @escaping @MainActor ([CGWindowID: CGRect]) -> Void
	) {
		precondition(
			Set(placements.map(\.window.id)).count == placements.count, "a window goes once")
		// A screen too small for its margins and gaps leaves a slot with no room: such a
		// window stays where it is.
		let placements = placements.filter { $0.frame.width > 0 && $0.frame.height > 0 }
		queue.async {
			let moves = placements.compactMap { Move(window: $0.window, target: $0.frame) }
			if let animation, !moves.isEmpty { Self.animate(moves, animation) }
			var results: [CGWindowID: CGRect] = [:]
			for move in moves {
				if let frame = move.finish() { results[move.window.id] = frame }
			}
			DispatchQueue.main.async { MainActor.assumeIsolated { completion(results) } }
		}
	}

	/// Places each window without animation, and returns where each ended up.
	func place(_ placements: [(window: SwitcherWindow, frame: CGRect)]) async
		-> [CGWindowID: CGRect]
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
				move.set(move.frame(at: progress))
				// Too slow to keep up: it jumps to the end in `finish` instead.
				return Date().timeIntervalSince(stepBegan) < interval * 1.5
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
			element.set(kAXMinimizedAttribute, to: kCFBooleanFalse)
		}
		app = AXUIElementCreateApplication(window.pid)
		app.setTimeout(0.25)
		enhanced = app.attribute("AXEnhancedUserInterface") ?? false
		if enhanced {
			app.set("AXEnhancedUserInterface", to: kCFBooleanFalse)
		}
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

	func set(_ frame: CGRect) {
		Self.set(element, position: frame.origin)
		Self.set(element, size: frame.size)
	}

	/// The final frame, firmly, then where the window actually is.
	func finish() -> CGRect? {
		defer {
			if enhanced {
				app.set("AXEnhancedUserInterface", to: kCFBooleanTrue)
			}
		}
		precondition(!Thread.isMainThread, "moves run on the tiler's queue")
		Self.set(element, size: target.size)
		Self.set(element, position: target.origin)
		Self.set(element, size: target.size)
		precondition(target.width > 0, "the target has a size")
		guard let origin = element.pointAttribute(kAXPositionAttribute),
			let size = element.sizeAttribute(kAXSizeAttribute)
		else { return target }
		return CGRect(origin: origin, size: size)
	}

	private static func set(_ ax: AXUIElement, size: CGSize) {
		var size = size
		// P9 exception: AXValueCreate copies the local it's pointed at.
		guard let value = unsafe AXValueCreate(.cgSize, &size) else { return }
		ax.set(kAXSizeAttribute, to: value)
	}

	private static func set(_ ax: AXUIElement, position: CGPoint) {
		var position = position
		// P9 exception: AXValueCreate copies the local it's pointed at.
		guard let value = unsafe AXValueCreate(.cgPoint, &position) else { return }
		ax.set(kAXPositionAttribute, to: value)
	}
}
