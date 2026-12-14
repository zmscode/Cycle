import AppKit
import CycleCore
import SwiftUI

/// The setup window: one row per permission, live status, and a draggable Cycle icon to
/// drop into System Settings' list. While Settings is open the window docks beside it.
@MainActor
final class PermissionsWindow: PermissionsObserver {
	private let permissions: Permissions
	private var window: NSWindow?
	private let sidecar = SettingsSidecar()
	let dropGuide = DropGuide()

	/// The step whose Settings pane was opened last, so each pane opens once per step.
	private var openedStep: Permissions.Step?

	init(permissions: Permissions) {
		self.permissions = permissions
	}

	func show() {
		permissions.observer = self
		permissions.refresh()
		permissions.startPolling()
		precondition(permissions.observer === self, "grants changing move the steps on")
		if window == nil {
			let window = NSWindow(
				contentRect: NSRect(x: 0, y: 0, width: 460, height: 560),
				styleMask: [.titled, .closable, .fullSizeContentView],
				backing: .buffered, defer: false)
			window.titlebarAppearsTransparent = true
			window.titleVisibility = .hidden
			window.isMovableByWindowBackground = true
			window.isReleasedWhenClosed = false
			window.contentView = NSHostingView(
				rootView: PermissionsView(permissions: permissions, owner: self))
			window.center()
			self.window = window
		}
		precondition(window != nil, "the window exists once shown")
		NSApp.activate()
		window?.makeKeyAndOrderFront(nil)
		advance()
	}

	func permissionsChanged() { advance() }

	/// Opens System Settings at the current step's list: Accessibility first, then, once
	/// Cycle is detected there, Screen Recording. Finishing undocks the window.
	func advance() {
		if permissions.step == nil, CommandLine.arguments.contains("--setup"),
			openedStep == nil
		{
			openedStep = .accessibility
			openPane(Permissions.Step.accessibility.pane)
			precondition(
				window?.level != .normal || window == nil, "the window floats over Settings")
			return
		}
		guard let step = permissions.step else {
			openedStep = nil
			sidecar.stop()
			window?.level = .normal
			if window?.isVisible == true {
				NSApp.activate()
				window?.makeKeyAndOrderFront(nil)
			}
			return
		}
		guard step != openedStep else { return }
		openedStep = step
		openPane(step.pane)
		precondition(openedStep == permissions.step, "the opened pane is the missing grant's")
	}

	/// Opens the pane for `pane` and docks beside System Settings, floating so the window
	/// (and the icon to drag) stays visible over it.
	func openPane(_ pane: String) {
		precondition(
			Permissions.Step(rawValue: pane) != nil, "only the setup steps' panes are opened")
		permissions.openSettings(pane)
		guard let window else { return }
		window.level = .floating
		sidecar.follow(with: window)
		precondition(window.level == .floating, "the window stays over System Settings")
	}

	func iconDrag(_ phase: DraggableAppIcon.Phase) {
		switch phase {
		case .began:
			guard let settings = SystemSettingsWindow.find(), !settings.frame.isEmpty else {
				return
			}
			dropGuide.show(target: settings)
		case .ended:
			dropGuide.hide()
			permissions.refresh()
			precondition(window != nil, "the icon is dragged out of the setup window")
		}
	}
}
