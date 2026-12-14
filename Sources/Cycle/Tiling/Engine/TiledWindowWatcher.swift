import AppKit
import ApplicationServices

/// Hears what happens to tiled windows.
@MainActor
protocol TiledWindowWatcherDelegate: AnyObject {
	func windowDestroyed(_ id: CGWindowID)
	/// Moved or resized (by Cycle or by the user: the delegate tells them apart).
	func windowChanged(_ id: CGWindowID)
}

/// Tells Cycle when a tiled window closes, moves or resizes, through an Accessibility
/// observer per app.
@MainActor
final class TiledWindowWatcher {
	weak var delegate: (any TiledWindowWatcherDelegate)?

	private var observers: [pid_t: AXObserver] = [:]
	private var watched: [CGWindowID: (pid: pid_t, element: AXUIElement, token: WatchToken)] =
		[:]

	/// Starts watching `window`, if it isn't watched already.
	func watch(_ window: SwitcherWindow) {
		guard watched[window.id] == nil, let element = window.axElement,
			let observer = observer(for: window.pid)
		else { return }
		// The token rides along as the refcon; `watched` keeps it alive until the
		// notifications are removed.
		let token = WatchToken(watcher: self, id: window.id)
		let refcon = Unmanaged.passUnretained(token).toOpaque()
		let result = AXObserverAddNotification(
			observer, element, kAXUIElementDestroyedNotification as CFString, refcon)
		guard result == .success || result == .notificationAlreadyRegistered else { return }
		for name in Self.changes {
			AXObserverAddNotification(observer, element, name as CFString, refcon)
		}
		watched[window.id] = (window.pid, element, token)
		assert(observers[window.pid] != nil, "the app's observer is running")
		assert(watched[window.id]?.token.id == window.id, "the token names its window")
	}

	/// A watched window's frame now, read through Accessibility.
	func frame(of id: CGWindowID) -> CGRect? {
		guard let element = watched[id]?.element,
			let origin = element.pointAttribute(kAXPositionAttribute),
			let size = element.sizeAttribute(kAXSizeAttribute)
		else { return nil }
		assert(size.width >= 0, "a window's width is never negative")
		assert(size.height >= 0, "a window's height is never negative")
		return CGRect(origin: origin, size: size)
	}

	private static let changes = [kAXMovedNotification, kAXResizedNotification]

	/// Stops watching every window not in `ids`.
	func keep(only ids: Set<CGWindowID>) {
		for (id, entry) in watched where !ids.contains(id) {
			if let observer = observers[entry.pid] {
				AXObserverRemoveNotification(
					observer, entry.element, kAXUIElementDestroyedNotification as CFString)
				for name in Self.changes {
					AXObserverRemoveNotification(observer, entry.element, name as CFString)
				}
			}
			watched[id] = nil
		}
		let pids = Set(watched.values.map(\.pid))
		for (pid, observer) in observers where !pids.contains(pid) {
			CFRunLoopRemoveSource(
				CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
			observers[pid] = nil
		}
		assert(watched.keys.allSatisfy(ids.contains), "only `ids` are still watched")
		assert(Set(observers.keys) == Set(watched.values.map(\.pid)), "no idle observers")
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
		assert(observers[pid] == nil, "one observer per app")
		var observer: AXObserver?
		guard AXObserverCreate(pid, windowNotification, &observer) == .success, let observer else {
			return nil
		}
		CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
		observers[pid] = observer
		assert(observers.count >= 1, "the new observer is kept")
		return observer
	}
}

/// What an Accessibility notification carries back to the watcher: the C callback can't
/// capture anything, so it finds the watcher and the window through this.
@MainActor
private final class WatchToken {
	weak var watcher: TiledWindowWatcher?
	let id: CGWindowID

	init(watcher: TiledWindowWatcher, id: CGWindowID) {
		self.watcher = watcher
		self.id = id
	}
}

/// The window's token rides along as the notification's refcon.
private func windowNotification(
	_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
	_ refcon: UnsafeMutableRawPointer?
) {
	guard let refcon else { return }
	precondition(Thread.isMainThread, "observers run on the main run loop")
	assert(CFGetTypeID(element) == AXUIElementGetTypeID(), "notifications come from elements")
	let destroyed = (notification as String) == kAXUIElementDestroyedNotification
	MainActor.assumeIsolated {
		let token = Unmanaged<WatchToken>.fromOpaque(refcon).takeUnretainedValue()
		if destroyed {
			token.watcher?.destroyed(token.id)
		} else {
			token.watcher?.changed(token.id)
		}
	}
}
