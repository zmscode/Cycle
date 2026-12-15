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
		let token = WatchToken(watcher: self, id: kCGNullWindowID, pid: pid)
		// P9 exception: as in `watch`, the token is the refcon, kept alive by `awaiting`.
		let refcon = unsafe Unmanaged.passUnretained(token).toOpaque()
		var any = false
		for name in Self.appearances {
			any = unsafe observer.add(name, on: element, refcon: refcon) || any
		}
		guard any else { return dropIdleObservers() }
		awaiting[pid] = (element, token)
		precondition(awaiting.count <= Self.awaitingMax, "the apps awaited are bounded")
	}

	func stopAwaiting(_ pid: pid_t) {
		guard let entry = awaiting.removeValue(forKey: pid) else { return }
		if let observer = observers[pid] {
			for name in Self.appearances { observer.remove(name, on: entry.element) }
		}
		dropIdleObservers()
		precondition(awaiting[pid] == nil, "the app is no longer awaited")
	}

	/// Starts watching `window`, if it isn't watched already.
	func watch(_ window: SwitcherWindow) {
		guard watched[window.id] == nil, let element = window.axElement,
			let observer = observer(for: window.pid)
		else { return }
		// The token rides along as the refcon; `watched` keeps it alive until the
		// notifications are removed.
		let token = WatchToken(watcher: self, id: window.id, pid: window.pid)
		// P9 exception: an AX notification carries its context only as a raw pointer. The
		// pointer is unretained, and `watched` holds the token for as long as it's registered.
		let refcon = unsafe Unmanaged.passUnretained(token).toOpaque()
		guard unsafe observer.add(kAXUIElementDestroyedNotification, on: element, refcon: refcon)
		else { return }
		for name in Self.changes
		where unsafe !observer.add(name, on: element, refcon: refcon) {
			// Still watched for closing; a move it can't report is found when the layout is
			// next read against the window's frame.
			Logger.cycle.error("window \(window.id) won't report \(name)")
		}
		watched[window.id] = (window.pid, element, token)
		precondition(observers[window.pid] != nil, "the app's observer is running")
		precondition(watched[window.id]?.token.id == window.id, "the token names its window")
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
				observer.remove(kAXUIElementDestroyedNotification, on: entry.element)
				for name in Self.changes {
					observer.remove(name, on: entry.element)
				}
			}
			watched[id] = nil
		}
		dropIdleObservers()
		precondition(watched.keys.allSatisfy(ids.contains), "only `ids` are still watched")
	}

	/// Lets go of the observers of apps with nothing watched or awaited.
	private func dropIdleObservers() {
		let pids = Set(watched.values.map(\.pid)).union(awaiting.keys)
		for (pid, observer) in observers where !pids.contains(pid) {
			CFRunLoopRemoveSource(
				CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
			observers[pid] = nil
		}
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
		guard watched.removeValue(forKey: id) != nil else { return }
		delegate?.windowDestroyed(id)
	}

	private func observer(for pid: pid_t) -> AXObserver? {
		if let observer = observers[pid] { return observer }
		guard pid > 0 else { return nil }
		precondition(observers[pid] == nil, "one observer per app")
		var observer: AXObserver?
		// P9 exception: the AX observer API takes a C callback, whose context is a raw pointer.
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
	/// The window watched, or no window for an app being awaited.
	let id: CGWindowID
	let pid: pid_t

	init(watcher: TiledWindowWatcher, id: CGWindowID, pid: pid_t) {
		self.watcher = watcher
		self.id = id
		self.pid = pid
	}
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
	// P9 exception: the refcon is the token `watch` registered, which `watched` keeps alive
	// until the notification is removed. The token is main-actor bound, so it may cross.
	let token = unsafe Unmanaged<WatchToken>.fromOpaque(refcon).takeUnretainedValue()
	MainActor.assumeIsolated {
		if token.id == kCGNullWindowID {
			token.watcher?.appeared(in: token.pid)
		} else if destroyed {
			token.watcher?.destroyed(token.id)
		} else {
			token.watcher?.changed(token.id)
		}
	}
}
