import AppKit
import ApplicationServices
import CycleCore

/// Most-recently-used window order — DockDoor's `lastInteractionTime` and its
/// "Switcher Last Focused Time" sort. Watches app activation and each app's
/// focused-window changes through AX observers.
@MainActor
final class MRUTracker {
	private var uses = UseOrder()
	private var observers: [pid_t: AXObserver] = [:]
	/// Apps that let a call time out; they're tried again when next activated.
	private var frozen = FrozenApps()
	private var workspaceTokens: [NSObjectProtocol] = []

	func start() {
		precondition(workspaceTokens.isEmpty, "the tracker starts once")
		let center = NSWorkspace.shared.notificationCenter
		workspaceTokens.append(
			center.addObserver(
				forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
			) { [weak self] note in
				guard
					let app = note.userInfo?[NSWorkspace.applicationUserInfoKey]
						as? NSRunningApplication
				else { return }
				let pid = app.processIdentifier
				// An app that has already quit reports -1.
				guard pid > 0 else { return }
				MainActor.assumeIsolated {
					self?.observe(pid)
					self?.touchFocusedWindow(of: pid)
				}
			})
		workspaceTokens.append(
			center.addObserver(
				forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
			) { [weak self] note in
				guard
					let app = note.userInfo?[NSWorkspace.applicationUserInfoKey]
						as? NSRunningApplication
				else { return }
				let pid = app.processIdentifier
				MainActor.assumeIsolated { self?.observe(pid) }
			})
		workspaceTokens.append(
			center.addObserver(
				forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
				queue: .main
			) { [weak self] note in
				guard
					let app = note.userInfo?[NSWorkspace.applicationUserInfoKey]
						as? NSRunningApplication
				else { return }
				let pid = app.processIdentifier
				MainActor.assumeIsolated { self?.unobserve(pid) }
			})
		precondition(workspaceTokens.count == 3, "activation, launch and quit are watched")
		let apps = NSWorkspace.shared.runningApplications
		for app in apps where app.activationPolicy == .regular {
			observe(app.processIdentifier)
		}
		// Seed with the current front-to-back order so the first session is sensible.
		let windows = WindowServer.windows([.optionOnScreenOnly, .excludeDesktopElements])
		uses.seed(windows.map(\.id), now: Date.timeIntervalSinceReferenceDate)
	}

	/// Counts the frontmost app's focused window as just used. A session starts from the
	/// window being left, even if a focus change was missed (a window that opened while
	/// its app was already active).
	func touchFrontmost() {
		guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
			pid != ProcessInfo.processInfo.processIdentifier, pid > 0
		else { return }
		touchFocusedWindow(of: pid)
	}

	func touch(_ windowID: CGWindowID) {
		uses.touch(windowID, at: Date.timeIntervalSinceReferenceDate)
	}

	/// The snapshot's windows, most recently used first. Windows that have closed since the
	/// last one are forgotten.
	func sort(_ snapshot: WindowEnumerator.Snapshot) -> [SwitcherWindow] {
		// An empty list is the window server failing to answer, not every window closing.
		if !snapshot.zOrder.isEmpty {
			let open = Set(snapshot.zOrder.keys).union(snapshot.windows.map(\.id))
			uses.keep(only: open, readAt: snapshot.readAt)
		}
		return uses.sort(snapshot.windows, zOrder: snapshot.zOrder)
	}

	private func touchFocusedWindow(of pid: pid_t) {
		precondition(pid > 0, "only a running app has a focused window")
		let app = AXUIElementCreateApplication(pid)
		app.setTimeout(0.1)
		guard let window: AXUIElement = app.attribute(kAXFocusedWindowAttribute) else { return }
		var wid: CGWindowID = 0
		// P9 exception: this call MAY take a pointer, because only this SPI gives an element's
		// window ID. The ID MUST be used only after `.success`, and only when it isn't 0.
		if unsafe _AXUIElementGetWindow(window, &wid) == .success, wid != 0 { touch(wid) }
		precondition(wid == 0 || uses.contains(wid), "a focused window counts as used")
	}

	private func observe(_ pid: pid_t) {
		// An app that has already quit reports -1.
		guard pid > 0, observers[pid] == nil, pid != ProcessInfo.processInfo.processIdentifier,
			!frozen.contains(pid)
		else { return }
		var observer: AXObserver?
		let callback: AXObserverCallback = { _, element, _, refcon in
			guard let refcon = unsafe refcon else { return }
			// P9 exception: the refcon MAY be read back as the tracker, because a C callback
			// can't capture it. It's passed unretained below, so the tracker MUST stay alive
			// as long as the main run loop runs.
			let tracker = unsafe Unmanaged<MRUTracker>.fromOpaque(refcon).takeUnretainedValue()
			var wid: CGWindowID = 0
			var target = element
			// App-level notifications hand us the app; resolve its focused window.
			if let focused: AXUIElement = element.attribute(kAXFocusedWindowAttribute) {
				target = focused
			}
			if unsafe _AXUIElementGetWindow(target, &wid) == .success, wid != 0 {
				tracker.touch(wid)
			}
		}
		// P9 exception: this call MAY pass a C callback and a pointer, because AX observers
		// have no other form. The callback MUST capture nothing: it finds its context through
		// the refcon.
		guard unsafe AXObserverCreate(pid, callback, &observer) == .success, let observer else {
			return
		}
		let element = AXUIElementCreateApplication(pid)
		let refcon = unsafe Unmanaged.passUnretained(self).toOpaque()
		var any = false
		for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
			any =
				unsafe frozen.add(name, to: observer, of: pid, on: element, refcon: refcon)
				|| any
		}
		// An app still launching may refuse; it's tried again when it's next activated.
		guard any else { return }
		CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
		observers[pid] = observer
		precondition(observers.keys.allSatisfy { $0 != getpid() }, "Cycle never watches itself")
	}

	private func unobserve(_ pid: pid_t) {
		guard let observer = observers.removeValue(forKey: pid) else { return }
		CFRunLoopRemoveSource(
			CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
	}
}
