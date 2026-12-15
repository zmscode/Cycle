import AppKit
import ApplicationServices
import CycleCore
import os

/// Hears what happens to tiled windows.
@MainActor
protocol TiledWindowWatcherDelegate: AnyObject {
	func windowDestroyed(_ id: CGWindowID)
	/// Moved or resized (by Cycle or by the user: the delegate tells them apart).
	func windowChanged(_ id: CGWindowID)
	/// An app being awaited opened a window or retitled one: time to look for its
	/// remembered windows.
	func windowsAppeared(in pid: pid_t)
}

/// Tells Cycle when a tiled window closes, moves or resizes, through an Accessibility
/// observer per app.
@MainActor
final class TiledWindowWatcher {
	weak var delegate: (any TiledWindowWatcherDelegate)?

	private var observers: [pid_t: AXObserver] = [:]
	private var watched: [CGWindowID: (pid: pid_t, element: AXUIElement, token: WatchToken)] =
		[:]
	/// Apps whose windows are wanted as they open (to restore them), by pid.
	private var awaiting: [pid_t: (element: AXUIElement, token: WatchToken)] = [:]
	/// Tokens whose notifications couldn't be removed (the app was frozen), so one can still
	/// arrive with a pointer to them. Kept until the app's observer goes, and used again if
	/// the same window or app is watched again.
	private var leftover: [WatchKey: WatchToken] = [:]
	private var frozen = FrozenApps()

	/// The most apps awaited at once: more than any login or workspace opens.
	static let awaitingMax = 64

	/// What an awaited app reports: a new window, and a window's title (which often comes
	/// after the window, and is what remembered windows are matched by).
	private static let appearances = [kAXWindowCreatedNotification, kAXTitleChangedNotification]

	var awaitedApps: Set<pid_t> { Set(awaiting.keys) }

	/// Reports `pid`'s windows as they open, until `stopAwaiting`.
	func awaitWindows(of pid: pid_t) {
		guard awaiting[pid] == nil, awaiting.count < Self.awaitingMax,
			let observer = observer(for: pid)
		else { return }
		let element = AXUIElementCreateApplication(pid)
		let token = token(for: WatchKey(pid: pid, id: kCGNullWindowID))
		// P9 exception: the token MAY be passed as a raw pointer, because an AX notification
		// carries its context no other way. It's unretained, so `awaiting` or `leftover` MUST
		// hold the token while a notification is registered.
		let refcon = unsafe Unmanaged.passUnretained(token).toOpaque()
		var any = false
		for name in Self.appearances {
			any =
				unsafe frozen.add(name, to: observer, of: pid, on: element, refcon: refcon)
				|| any
		}
		guard any else {
			leftover[token.key] = token
			return dropIdleObservers()
		}
		awaiting[pid] = (element, token)
		precondition(awaiting.count <= Self.awaitingMax, "the apps awaited are bounded")
	}

	func stopAwaiting(_ pid: pid_t) {
		guard let entry = awaiting.removeValue(forKey: pid) else { return }
		if let observer = observers[pid] {
			stop(Self.appearances, observer, entry.element, entry.token)
		}
		dropIdleObservers()
		precondition(awaiting[pid] == nil, "the app is no longer awaited")
	}

	/// Starts watching `window`, if it isn't watched already.
	func watch(_ window: SwitcherWindow) {
		guard watched[window.id] == nil, let element = window.axElement,
			let observer = observer(for: window.pid)
		else { return }
		// The token rides along as the refcon; `watched`, then `leftover` if they can't be
		// removed, keeps it alive as long as the notifications are registered.
		let token = token(for: WatchKey(pid: window.pid, id: window.id))
		// P9 exception: the token MAY be passed as a raw pointer, because an AX notification
		// carries its context no other way. It's unretained, so `watched` or `leftover` MUST
		// hold the token while a notification is registered.
		let refcon = unsafe Unmanaged.passUnretained(token).toOpaque()
		guard
			unsafe frozen.add(
				kAXUIElementDestroyedNotification, to: observer, of: window.pid, on: element,
				refcon: refcon)
		else {
			leftover[token.key] = token
			return dropIdleObservers()
		}
		for name in Self.changes
		where unsafe !frozen.add(
			name, to: observer, of: window.pid, on: element, refcon: refcon)
		{
			// Still watched for closing; a move it can't report is found when the layout is
			// next read against the window's frame.
			Logger.cycle.error("window \(window.id) won't report \(name)")
		}
		watched[window.id] = (window.pid, element, token)
		precondition(observers[window.pid] != nil, "the app's observer is running")
		precondition(watched[window.id]?.token.key.id == window.id, "the token names its window")
	}

	/// A watched window's frame now, read through Accessibility.
	func frame(of id: CGWindowID) -> CGRect? {
		guard let element = watched[id]?.element,
			let origin = element.pointAttribute(kAXPositionAttribute),
			let size = element.sizeAttribute(kAXSizeAttribute)
		else { return nil }
		precondition(size.width >= 0, "sizeAttribute refuses negative widths")
		return CGRect(origin: origin, size: size)
	}

	private static let changes = [kAXMovedNotification, kAXResizedNotification]

	/// Stops watching every window not in `ids`.
	func keep(only ids: Set<CGWindowID>) {
		for (id, entry) in watched where !ids.contains(id) {
			if let observer = observers[entry.pid] {
				stop(
					[kAXUIElementDestroyedNotification] + Self.changes, observer, entry.element,
					entry.token)
			}
			watched[id] = nil
		}
		dropIdleObservers()
		precondition(watched.keys.allSatisfy(ids.contains), "only `ids` are still watched")
	}

	/// The token for what `key` names: the one left over, if a notification may still hold it.
	private func token(for key: WatchKey) -> WatchToken {
		precondition(key.pid > 0, "only a running app is watched")
		return leftover.removeValue(forKey: key) ?? WatchToken(watcher: self, key: key)
	}

	/// Stops listening for `names`. If the app won't answer, `token` is kept, since the
	/// notifications still point at it.
	private func stop(
		_ names: [String], _ observer: AXObserver, _ element: AXUIElement, _ token: WatchToken
	) {
		precondition(!names.isEmpty, "something is being listened for")
		var isStopped = true
		for name in names {
			isStopped =
				frozen.remove(name, from: observer, of: token.key.pid, on: element) && isStopped
		}
		if !isStopped { leftover[token.key] = token }
	}

	/// Lets go of the observers of apps with nothing watched or awaited, and of the tokens
	/// only they could still reach.
	private func dropIdleObservers() {
		let pids = Set(watched.values.map(\.pid)).union(awaiting.keys)
		for (pid, observer) in observers where !pids.contains(pid) {
			CFRunLoopRemoveSource(
				CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
			observers[pid] = nil
		}
		leftover = leftover.filter { observers[$0.key.pid] != nil }
		precondition(Set(observers.keys).isSubset(of: pids), "no idle observers")
	}

	fileprivate func appeared(in pid: pid_t) {
		guard awaiting[pid] != nil else { return }
		delegate?.windowsAppeared(in: pid)
	}

	fileprivate func changed(_ id: CGWindowID) {
		guard watched[id] != nil else { return }
		delegate?.windowChanged(id)
	}

	fileprivate func destroyed(_ id: CGWindowID) {
		guard let entry = watched.removeValue(forKey: id) else { return }
		if let observer = observers[entry.pid] {
			stop(Self.changes, observer, entry.element, entry.token)
		}
		delegate?.windowDestroyed(id)
	}

	private func observer(for pid: pid_t) -> AXObserver? {
		if let observer = observers[pid] { return observer }
		guard pid > 0 else { return nil }
		precondition(observers[pid] == nil, "one observer per app")
		var observer: AXObserver?
		// P9 exception: this call MAY pass a C callback and a pointer, because AX observers
		// have no other form. The callback MUST capture nothing: it finds its context through
		// the refcon.
		guard unsafe AXObserverCreate(pid, windowNotification, &observer) == .success,
			let observer
		else {
			return nil
		}
		CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
		observers[pid] = observer
		precondition(observers.count >= 1, "the new observer is kept")
		return observer
	}
}

/// What an Accessibility notification carries back to the watcher: the C callback can't
/// capture anything, so it finds the watcher and the window through this.
@MainActor
private final class WatchToken {
	weak var watcher: TiledWindowWatcher?
	let key: WatchKey

	init(watcher: TiledWindowWatcher, key: WatchKey) {
		self.watcher = watcher
		self.key = key
	}
}

private struct WatchKey: Hashable {
	let pid: pid_t
	/// The window watched, or no window for an app being awaited.
	let id: CGWindowID
}

/// The window's token rides along as the notification's refcon.
private func windowNotification(
	_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
	_ refcon: UnsafeMutableRawPointer?
) {
	guard let refcon = unsafe refcon else { return }
	precondition(Thread.isMainThread, "observers run on the main run loop")
	precondition(CFGetTypeID(element) == AXUIElementGetTypeID(), "notifications come from elements")
	let destroyed = (notification as String) == kAXUIElementDestroyedNotification
	// P9 exception: the refcon MAY be read back as a token, because a C callback can't capture
	// one. Every refcon registered with this callback MUST be a `WatchToken` that the watcher
	// still holds, and the token MUST be used only on the main thread.
	let token = unsafe Unmanaged<WatchToken>.fromOpaque(refcon).takeUnretainedValue()
	MainActor.assumeIsolated {
		if token.key.id == kCGNullWindowID {
			token.watcher?.appeared(in: token.key.pid)
		} else if destroyed {
			token.watcher?.destroyed(token.key.id)
		} else {
			token.watcher?.changed(token.key.id)
		}
	}
}
