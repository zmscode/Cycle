import CoreGraphics
import Foundation
import RiftCore

/// Each display's tiling layout. What's remembered is a Rift tree of `RememberedSlot`s
/// (windows by app and title, and empty preset slots), keyed by display UUID; windows open
/// now are bound to the remembered ones they are. The live layout of window ids is worked
/// out from the two:
///
/// - A window that's been moved or resized since Cycle placed it is forgotten.
/// - A window that closes is forgotten; its neighbours take the space, or with gap filling
///   off it leaves an empty slot.
/// - A window whose app quits stays remembered but unbound ("away"); its neighbours take
///   the space meanwhile (an empty slot with gap filling off), and it's bound again when a
///   matching window turns up.
@MainActor
package protocol TilingStoreObserver: AnyObject {
	/// `remembered` changed: time to save it.
	func rememberedChanged()
}

@MainActor
package final class TilingStore {
	package private(set) var remembered: [String: RiftLayout<RememberedSlot>]
	package weak var observer: (any TilingStoreObserver)?

	private var bindings: [RememberedWindow: CGWindowID] = [:]
	private var identities: [CGWindowID: RememberedWindow] = [:]
	private var pids: [CGWindowID: pid_t] = [:]
	/// Where each tiled window actually ended up (apps can round or clamp a frame).
	private var placed: [CGWindowID: CGRect] = [:]
	/// When each restored window was bound: closing again straight away means it wasn't
	/// really the remembered window (a launch panel, a splash screen).
	private var restoredAt: [CGWindowID: Date] = [:]

	/// Closing a window closes up its row (true), or leaves an empty slot (false).
	package var fillsGaps: Bool

	package init(remembered: [String: RiftLayout<RememberedSlot>], fillsGaps: Bool) {
		// Layouts saved before split IDs were kept apart can share them between displays.
		var apart: [String: RiftLayout<RememberedSlot>] = [:]
		for (display, tree) in remembered {
			apart[display] = Self.apart(tree, from: apart, display: display)
		}
		self.remembered = apart
		self.fillsGaps = fillsGaps
	}

	/// Windows tiled right now.
	package var tiledWindowIDs: Set<CGWindowID> { Set(identities.keys) }

	/// Whether any remembered window is waiting for its app to come back.
	package var hasAwayWindows: Bool {
		precondition(isBound, "bindings and identities agree")
		let away = remembered.values.contains { tree in
			tree.paneIDs.contains { slot in
				if case .window(let window) = slot { bindings[window] == nil } else { false }
			}
		}
		precondition(away || bindings.count >= rememberedWindowCount, "no away windows: all bound")
		return away
	}

	/// Every window in a remembered layout, bound or away.
	private var rememberedWindowCount: Int {
		remembered.values.flatMap(\.paneIDs).filter { if case .window = $0 { true } else { false } }
			.count
	}

	/// `bindings` and `identities` are each other's inverse, with a process for each window.
	private var isBound: Bool {
		bindings.count == identities.count && pids.count == identities.count
			&& identities.allSatisfy { bindings[$0.value] == $0.key }
	}

	/// The app a tiled window belongs to.
	package func pid(of id: CGWindowID) -> pid_t? { pids[id] }

	package func isAway(bundleID: String) -> Bool {
		precondition(!bundleID.isEmpty, "an app has a bundle ID")
		let away = remembered.values.contains { tree in
			tree.paneIDs.contains { slot in
				guard case .window(let window) = slot else { return false }
				return window.bundleID == bundleID && bindings[window] == nil
			}
		}
		precondition(!away || hasAwayWindows, "an away app's windows are away")
		return away
	}

	// MARK: Reading

	/// `display`'s live layout. Windows in `windows` that have moved since Cycle placed them
	/// are forgotten first (windows not in the list are left alone: they may only be
	/// filtered out of a session).
	package func layout(for display: String, windows: [SwitcherWindow] = [])
		-> RiftLayout<CGWindowID>?
	{
		precondition(!display.isEmpty, "a display has an ID")
		forgetMoved(windows)
		precondition(isBound, "bindings and identities agree")
		return live(display)
	}

	/// The live layout: remembered windows mapped to the windows bound to them.
	private func live(_ display: String) -> RiftLayout<CGWindowID>? {
		guard var tree = remembered[display] else { return nil }
		// Away windows: gone from the layout, or empty slots holding their place.
		for slot in tree.paneIDs {
			guard case .window(let window) = slot, bindings[window] == nil else { continue }
			if fillsGaps {
				guard let rest = tree.removingProportionally(slot) else { return nil }
				tree = rest
			} else {
				let empty = RememberedSlot.empty(slot: Self.freeSlot(in: tree))
				tree = tree.replacing(.pane(slot)) { _ in .pane(empty) } ?? tree
			}
		}
		let layout = tree.mapPanes { slot in
			switch slot {
			case .window(let window): bindings[window] ?? TilingSlot.placeholder(0)
			case .empty(let number): TilingSlot.placeholder(number)
			}
		}
		let windows = layout.paneIDs.filter { !TilingSlot.isPlaceholder($0) }
		precondition(windows.allSatisfy { identities[$0] != nil }, "every live window is bound")
		precondition(Set(windows).count == windows.count, "a window is in a layout once")
		return layout
	}

	// MARK: Changing

	/// Remembers `layout` for `display`, as dropped. Its windows leave every other display's
	/// layout, and windows away from this display are let go (the new arrangement wins).
	/// Returns the other displays a window left.
	@discardableResult
	package func save(
		_ layout: RiftLayout<CGWindowID>, for display: String, windows: [SwitcherWindow]
	) -> Set<String> {
		var left: Set<String> = []
		precondition(!display.isEmpty, "a display has an ID")
		let byID = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
		let ids = Set(layout.paneIDs.filter { !TilingSlot.isPlaceholder($0) })
		for id in ids where identities[id] == nil {
			guard let window = byID[id] else { continue }
			bind(RememberedWindow(window), to: id, pid: window.pid)
		}
		// Off the other displays.
		for (other, tree) in remembered where other != display {
			var rest: RiftLayout<RememberedSlot>? = tree
			for slot in tree.paneIDs {
				guard case .window(let window) = slot, let id = bindings[window], ids.contains(id)
				else { continue }
				rest = rest?.removingProportionally(slot)
				left.insert(other)
			}
			remembered[other] = rest
		}
		// Windows that were here and aren't any more.
		for slot in remembered[display]?.paneIDs ?? [] {
			guard case .window(let window) = slot else { continue }
			if let id = bindings[window], !ids.contains(id) { unbind(id) }
		}
		let tree = layout.mapPanes { id -> RememberedSlot in
			if TilingSlot.isPlaceholder(id) { return .empty(slot: Int(CGWindowID.max - id)) }
			return identities[id].map(RememberedSlot.window)
				?? .window(RememberedWindow(windowID: id, bundleID: "", title: ""))
		}
		remembered[display] = Self.apart(tree, from: remembered, display: display)
		precondition(!left.contains(display), "the display saved isn't one left behind")
		precondition(isBound, "bindings and identities agree")
		observer?.rememberedChanged()
		return left
	}

	package func recordPlacement(_ id: CGWindowID, frame: CGRect) {
		placed[id] = frame
	}

	/// Whether a tiled window's `frame` is still where Cycle put it.
	package func isWherePlaced(_ id: CGWindowID, _ frame: CGRect) -> Bool {
		guard let then = placed[id] else { return true }
		return Self.matches(frame, then)
	}

	/// A tiled window settled at `frame`. If that isn't where Cycle put it, the user moved
	/// it: it leaves the layout. Returns its display, whose layout changed, else nil.
	package func windowMoved(_ id: CGWindowID, to frame: CGRect) -> String? {
		guard !isWherePlaced(id, frame) else { return nil }
		let display = forget(id)
		precondition(identities[id] == nil, "a window the user moved is let go")
		return display
	}

	/// What took a closed window away.
	package enum Loss: Equatable {
		/// The window was closed; its layout closes up.
		case window
		/// Its app quit: all its windows are away until it's back.
		case app(pid_t)
	}

	/// Whether `id` closed on its own or went with its app.
	package func loss(of id: CGWindowID, isRunning: (pid_t) -> Bool) -> Loss {
		guard let pid = pids[id] else { return .window }
		precondition(pid > 0, "a tiled window belongs to an app")
		return isRunning(pid) ? .window : .app(pid)
	}

	/// Takes a window out of the layout (the user moved it away). Returns its display.
	package func forget(_ id: CGWindowID) -> String? {
		guard let identity = identities[id] else { return nil }
		unbind(id)
		precondition(bindings[identity] == nil, "the window is let go")
		for (display, tree) in remembered where tree.contains(.window(identity)) {
			remembered[display] = tree.removingProportionally(.window(identity))
			precondition(remembered[display]?.contains(.window(identity)) != true, "it's gone")
			observer?.rememberedChanged()
			return display
		}
		return nil
	}

	/// The display a tiled window is laid out on.
	package func display(of id: CGWindowID) -> String? {
		guard let identity = identities[id] else { return nil }
		return remembered.first { $0.value.contains(.window(identity)) }?.key
	}

	/// `display`'s remembered tree, for undo.
	package func tree(for display: String) -> RiftLayout<RememberedSlot>? {
		remembered[display]
	}

	/// Puts back a remembered tree (undo), binding its windows that are still open. Returns
	/// every display whose live layout changed: `display`, and any other with an away window
	/// that was found open.
	package func restore(
		_ tree: RiftLayout<RememberedSlot>?, for display: String, windows: [SwitcherWindow]
	) -> Set<String> {
		remembered[display] = tree.map {
			Self.apart($0, from: remembered, display: display)
		}
		let changed = bind(windows).union([display])
		precondition(
			remembered[display]?.paneIDs == tree?.paneIDs, "the tree is put back as it was")
		precondition(isBound, "bindings and identities agree")
		observer?.rememberedChanged()
		return changed
	}

	/// A tiled window closed. Returns its display, whose layout changed.
	package func windowClosed(_ id: CGWindowID) -> String? {
		guard let identity = identities[id] else { return nil }
		precondition(bindings[identity] == id, "the window is bound to its identity")
		precondition(Self.restoreGrace > 0, "a restored window gets a moment")
		// Restored moments ago: it wasn't the remembered window after all, which stays away.
		if let bound = restoredAt[id], Date().timeIntervalSince(bound) < Self.restoreGrace {
			unbind(id)
			return displays(holding: [identity]).first
		}
		unbind(id)
		for (display, tree) in remembered where tree.contains(.window(identity)) {
			let slot = RememberedSlot.window(identity)
			if fillsGaps {
				remembered[display] = tree.removingProportionally(slot)
			} else {
				let empty = RememberedSlot.empty(slot: Self.freeSlot(in: tree))
				remembered[display] = tree.replacing(.pane(slot)) { _ in .pane(empty) } ?? tree
			}
			observer?.rememberedChanged()
			return display
		}
		return nil
	}

	/// An app quit: its windows are away until it's back. Returns the displays whose live
	/// layouts changed.
	package func appQuit(_ pid: pid_t) -> Set<String> {
		let gone = pids.filter { $0.value == pid }.map(\.key)
		guard !gone.isEmpty else { return [] }
		let identitiesGone = Set(gone.compactMap { identities[$0] })
		gone.forEach(unbind)
		precondition(!pids.values.contains(pid), "none of the app's windows are bound")
		precondition(identitiesGone.allSatisfy { bindings[$0] == nil }, "its windows are away")
		return displays(holding: identitiesGone)
	}

	/// Binds away windows to open windows that match them: the same window id (Cycle
	/// restarted), else the same app and title, else the same app. Returns the displays
	/// whose live layouts changed.
	package func bind(_ windows: [SwitcherWindow]) -> Set<String> {
		var candidates = windows.filter {
			// Minimized and hidden windows wait until they're shown: placing them would show
			// them. Dialogs and panels are never what was tiled.
			identities[$0.id] == nil && $0.bundleID != nil && $0.canTile
				&& !$0.isMinimized && !$0.isAppHidden && !$0.isDialog
		}
		guard !candidates.isEmpty else { return [] }
		let away = remembered.values.flatMap(\.paneIDs).compactMap { slot -> RememberedWindow? in
			guard case .window(let window) = slot, bindings[window] == nil else { return nil }
			return window
		}
		guard !away.isEmpty else { return [] }
		precondition(
			candidates.allSatisfy { identities[$0.id] == nil }, "only unbound windows bind")
		let rules: [(RememberedWindow, SwitcherWindow) -> Bool] = [
			{ $0.windowID == $1.id && $0.bundleID == $1.bundleID },
			{ $0.bundleID == $1.bundleID && $0.title == $1.title },
			// Same app only for windows with a title of their own: an untitled window, or one
			// named just for the app, is usually a launch panel or splash screen.
			{ $0.bundleID == $1.bundleID && !$1.title.isEmpty && $1.title != $1.appName },
		]
		var found: Set<RememberedWindow> = []
		for rule in rules {
			for identity in away where bindings[identity] == nil {
				guard let index = candidates.firstIndex(where: { rule(identity, $0) }) else {
					continue
				}
				let window = candidates.remove(at: index)
				bind(identity, to: window.id, pid: window.pid)
				restoredAt[window.id] = Date()
				found.insert(identity)
			}
		}
		precondition(isBound, "bindings and identities agree")
		return displays(holding: found)
	}

	/// Lays `display` out as `tree` (a workspace): the windows tiled there now are let go,
	/// the tree's windows leave any other display, and they're bound as they turn up.
	package func replace(_ tree: RiftLayout<RememberedSlot>, for display: String) {
		for slot in remembered[display]?.paneIDs ?? [] {
			guard case .window(let window) = slot, let id = bindings[window] else { continue }
			unbind(id)
		}
		let incoming = Set(
			tree.paneIDs.compactMap { slot -> RememberedWindow? in
				if case .window(let window) = slot { window } else { nil }
			})
		for (other, otherTree) in remembered where other != display {
			var rest: RiftLayout<RememberedSlot>? = otherTree
			for slot in otherTree.paneIDs {
				guard case .window(let window) = slot, incoming.contains(window) else { continue }
				if let id = bindings[window] { unbind(id) }
				rest = rest?.removingProportionally(slot)
			}
			remembered[other] = rest
		}
		for window in incoming {
			if let id = bindings[window] { unbind(id) }
		}
		precondition(incoming.allSatisfy { bindings[$0] == nil }, "the workspace's windows wait")
		precondition(isBound, "bindings and identities agree")
		remembered[display] = Self.apart(tree, from: remembered, display: display)
		observer?.rememberedChanged()
	}

	/// Forgets every away window (layout restoring was turned off).
	package func forgetAway() {
		for (display, tree) in remembered {
			var rest: RiftLayout<RememberedSlot>? = tree
			for slot in tree.paneIDs {
				guard case .window(let window) = slot, bindings[window] == nil else { continue }
				rest = rest?.removingProportionally(slot)
			}
			remembered[display] = rest
		}
		precondition(!hasAwayWindows, "no away window is left")
		precondition(isBound, "bindings and identities agree")
		observer?.rememberedChanged()
	}

	// MARK: Helpers

	/// Forgets windows in `windows` that aren't where Cycle put them.
	private func forgetMoved(_ windows: [SwitcherWindow]) {
		var changed = false
		precondition(Theme.Tiling.movedTolerance >= 0, "a tolerance is never negative")
		for window in windows {
			guard let identity = identities[window.id] else { continue }
			if let then = placed[window.id], Self.matches(window.bounds, then) { continue }
			unbind(window.id)
			for (display, tree) in remembered where tree.contains(.window(identity)) {
				remembered[display] = tree.removingProportionally(.window(identity))
			}
			changed = true
		}
		precondition(isBound, "bindings and identities agree")
		if changed { observer?.rememberedChanged() }
	}

	private func bind(_ identity: RememberedWindow, to id: CGWindowID, pid: pid_t) {
		bindings[identity] = id
		identities[id] = identity
		pids[id] = pid
	}

	private func unbind(_ id: CGWindowID) {
		if let identity = identities.removeValue(forKey: id) { bindings[identity] = nil }
		pids[id] = nil
		placed[id] = nil
		restoredAt[id] = nil
		precondition(identities[id] == nil, "the window is let go")
		precondition(!bindings.values.contains(id), "no identity still points at it")
	}

	private func displays(holding windows: Set<RememberedWindow>) -> Set<String> {
		let displays = Set(
			remembered.filter { _, tree in
				tree.paneIDs.contains { slot in
					if case .window(let window) = slot { windows.contains(window) } else { false }
				}
			}.keys)
		precondition(displays.count <= remembered.count, "only remembered displays")
		precondition(displays.allSatisfy { !$0.isEmpty }, "every display has an ID")
		return displays
	}

	/// `tree`, with new split IDs if any of its own are on another display: a grip is found
	/// by its split's ID, so no two displays may share one.
	private static func apart(
		_ tree: RiftLayout<RememberedSlot>, from layouts: [String: RiftLayout<RememberedSlot>],
		display: String
	) -> RiftLayout<RememberedSlot> {
		let taken = Set(layouts.filter { $0.key != display }.values.flatMap(\.splitIDs))
		let result = taken.isDisjoint(with: tree.splitIDs) ? tree : tree.withNewSplitIDs()
		precondition(taken.isDisjoint(with: result.splitIDs), "no split is on two displays")
		return result
	}

	/// An empty-slot number not used in `tree` (placeholder ids have room for 64).
	private static func freeSlot(in tree: RiftLayout<RememberedSlot>) -> Int {
		let used = Set(
			tree.paneIDs.compactMap { slot -> Int? in
				if case .empty(let number) = slot { number } else { nil }
			})
		precondition(used.allSatisfy { (0..<64).contains($0) }, "slot numbers fit a placeholder")
		let free = (0..<64).first { !used.contains($0) } ?? 63
		precondition(
			!used.contains(free) || used.count == 64, "the slot is free unless all are used")
		return free
	}

	/// How long a restored window has to stay open to count as the remembered one.
	private static let restoreGrace: TimeInterval = 10

	private static func matches(_ a: CGRect, _ b: CGRect) -> Bool {
		let tolerance = Theme.Tiling.movedTolerance
		return abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
			&& abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
	}
}
