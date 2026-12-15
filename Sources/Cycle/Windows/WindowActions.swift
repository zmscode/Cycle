import AppKit
import ApplicationServices
import CycleCore
import os

/// Focus / close / minimize / quit, the way DockDoor's switcher does them: SkyLight to
/// bring the process (and its Space) forward with the right key window, then AXRaise.
enum WindowActions {
	static func focus(_ window: SwitcherWindow) {
		precondition(window.pid > 0, "only a running app is focused")
		guard let app = window.app else { return }
		if window.isWindowless {
			app.unhide()
			app.activate()
			return
		}
		precondition(window.id != kCGNullWindowID, "a window with a picture has an ID")
		if app.isHidden { app.unhide() }
		if window.isMinimized, let ax = window.axElement {
			report(ax.set(kAXMinimizedAttribute, to: kCFBooleanFalse), "unminimize", window)
		}
		if !SkyLight.setFrontProcess(pid: window.pid, windowID: window.id) {
			app.activate()
		}
		if let ax = window.axElement {
			// A hung app shouldn't hold the focus queue for AX's default six seconds.
			ax.setTimeout(0.25)
			let raised = ax.perform(kAXRaiseAction)
			let isMain = ax.set(kAXMainAttribute, to: kCFBooleanTrue)
			// Either one brings the window up; the app is already in front.
			report(raised || isMain, "raise", window)
		}
	}

	static func close(_ window: SwitcherWindow) {
		precondition(!window.isWindowless, "a windowless app has no window to close")
		precondition(window.id != kCGNullWindowID, "a window has an ID")
		guard let ax = window.axElement,
			let button: AXUIElement = ax.attribute(kAXCloseButtonAttribute)
		else { return }
		report(button.perform(kAXPressAction), "close", window)
	}

	static func toggleMinimize(_ window: SwitcherWindow) {
		precondition(!window.isWindowless, "a windowless app has no window to minimize")
		precondition(window.id != kCGNullWindowID, "a window has an ID")
		guard let ax = window.axElement else { return }
		let value: CFBoolean = window.isMinimized ? kCFBooleanFalse : kCFBooleanTrue
		report(ax.set(kAXMinimizedAttribute, to: value), "minimize", window)
	}

	static func toggleFullScreen(_ window: SwitcherWindow) {
		precondition(!window.isWindowless, "a windowless app has no window to fill the screen")
		precondition(window.id != kCGNullWindowID, "a window has an ID")
		guard let ax = window.axElement else { return }
		let isFull: Bool = ax.attribute("AXFullScreen") ?? false
		let value: CFBoolean = isFull ? kCFBooleanFalse : kCFBooleanTrue
		report(ax.set("AXFullScreen", to: value), "fill the screen with", window)
	}

	/// Logs an action the app refused. There's nothing more to do: the window is as it was,
	/// and the user sees that.
	private static func report(_ accepted: Bool, _ action: String, _ window: SwitcherWindow) {
		precondition(!action.isEmpty, "the log names the action")
		guard !accepted else { return }
		Logger.cycle.error("\(window.appName) refused to \(action) window \(window.id)")
	}

	static func quit(_ window: SwitcherWindow) {
		window.app?.terminate()
	}

	static func toggleHidden(_ window: SwitcherWindow) {
		guard let app = window.app else { return }
		if app.isHidden { app.unhide() } else { app.hide() }
	}
}
