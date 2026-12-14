import AppKit
import ApplicationServices
import SwiftUI
import os

/// Live state of the two grants Cycle needs, polled while anything is missing.
/// (DockDoor keeps the same pair in `SystemPermissions` / `PermissionState`.)
/// Told when a grant changes, so the setup window can move to the next step.
@MainActor
protocol PermissionsObserver: AnyObject {
	func permissionsChanged()
}

@Observable
@MainActor
final class Permissions {
	static let shared = Permissions()

	private(set) var accessibility = AXIsProcessTrusted()
	private(set) var screenRecording = CGPreflightScreenCaptureAccess()
	/// Screen Recording was granted while Cycle was running; captures only start
	/// working after a relaunch.
	private(set) var needsRelaunch = false

	/// Screen Recording is only for previews; with them off it isn't asked for.
	var needsScreenRecording: Bool { Settings.showPreviews }

	var allGranted: Bool { accessibility && (screenRecording || !needsScreenRecording) }

	/// The setup steps, in order. Accessibility comes first: without it there is no ⌘Tab.
	enum Step: String, Equatable {
		case accessibility = "Privacy_Accessibility"
		case screenRecording = "Privacy_ScreenCapture"

		/// The System Settings pane that lists the grant.
		var pane: String { rawValue }
	}

	/// The first permission still missing.
	var step: Step? {
		if !accessibility { return .accessibility }
		if !screenRecording, needsScreenRecording { return .screenRecording }
		return nil
	}

	/// Told after a refresh that changed a grant.
	weak var observer: PermissionsObserver?

	private var timer: Timer?
	private let launchedWithScreenRecording = CGPreflightScreenCaptureAccess()

	func startPolling() {
		guard timer == nil else { return }
		timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
			MainActor.assumeIsolated { self?.refresh() }
		}
		assert(timer?.isValid ?? false, "the poll is scheduled")
		assert(!allGranted || needsRelaunch || timer != nil, "the first poll is still to come")
	}

	func refresh() {
		let before = (accessibility, screenRecording)
		accessibility = AXIsProcessTrusted()
		screenRecording = CGPreflightScreenCaptureAccess()
		needsRelaunch = screenRecording && !launchedWithScreenRecording
		assert(screenRecording || !needsRelaunch, "a relaunch is only for a new grant")
		if before != (accessibility, screenRecording) { observer?.permissionsChanged() }
		if allGranted && !needsRelaunch {
			timer?.invalidate()
			timer = nil
		}
		assert(timer == nil || !allGranted || needsRelaunch, "polling stops once nothing waits")
	}

	func requestAccessibility() {
		let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
		precondition(!prompt.isEmpty, "the prompt option names a key")
		if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) {
			openSettings(Step.accessibility.pane)
		}
		startPolling()
		assert(timer != nil, "polling runs until the grant arrives")
	}

	func requestScreenRecording() {
		// The system prompt appears only the first time; after that the user has to switch it
		// on in Settings, so open the pane as well.
		if !CGRequestScreenCaptureAccess() {
			openSettings(Step.screenRecording.pane)
		}
		assert(needsScreenRecording || screenRecording, "previews are what need the grant")
		startPolling()
		assert(timer != nil, "polling runs until the grant arrives")
	}

	func openSettings(_ pane: String) {
		precondition(Step(rawValue: pane) != nil, "only the setup steps' panes are opened")
		let address = "x-apple.systempreferences:com.apple.preference.security?\(pane)"
		guard let url = URL(string: address) else {
			assertionFailure("a pane name makes a valid address: \(pane)")
			return
		}
		NSWorkspace.shared.open(url)
	}

	/// Starts a fresh copy once this one has exited, then quits.
	func relaunch() {
		let path = Bundle.main.bundlePath
		precondition(!path.isEmpty, "a running app has a bundle path")
		let task = Process()
		task.executableURL = URL(fileURLWithPath: "/bin/sh")
		task.arguments = ["-c", "sleep 0.5; /usr/bin/open -n \"$0\"", path]
		assert(task.arguments?.last == path, "the shell reads the path as $0")
		do {
			try task.run()
		} catch {
			// Quitting without a new copy started would leave the user with no Cycle.
			Logger.cycle.error("relaunching failed, staying open: \(error)")
			return
		}
		NSApp.terminate(nil)
	}
}
