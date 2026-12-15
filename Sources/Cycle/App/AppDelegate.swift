import AppKit
import ApplicationServices
import CycleCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
	// The app's one store, permissions and setup window, made here and passed down.
	private let settings: Settings
	private let permissions: Permissions
	private let permissionsWindow: PermissionsWindow
	private let controller: SwitcherController

	override init() {
		settings = Settings(store: ConfigStore(directory: ConfigStore.defaultDirectory))
		permissions = Permissions(settings: settings)
		permissionsWindow = PermissionsWindow(permissions: permissions)
		controller = SwitcherController(
			settings: settings, permissions: permissions, permissionsWindow: permissionsWindow)
		super.init()
	}

	func applicationDidFinishLaunching(_ notification: Notification) {
		precondition(NSApp.delegate === self, "launch reaches the app's own delegate")
		controller.start()
		precondition(settings.store.delegate === controller, "the controller watches cycle.config")
		// A window, not just the system prompts: the Screen Recording prompt only ever
		// appears once, and both are easy to dismiss.
		if !permissions.allGranted || CommandLine.arguments.contains("--setup") {
			permissionsWindow.show()
		}
		// `--workspace <name>` with no Cycle running before. Applying it reads the windows
		// itself, and waits for the apps it opens.
		let arguments = CommandLine.arguments
		if let index = arguments.firstIndex(of: "--workspace"),
			arguments.indices.contains(index + 1)
		{
			controller.applyWorkspace(named: arguments[index + 1])
		}
		// `--settings` opens the settings panel at launch (for checking its layout).
		if CommandLine.arguments.contains("--settings") {
			// P2 exception: a debugging flag; the panel opens after launch has settled.
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
				self?.controller.settingsPanel.showStandalone()
			}
		}
	}

	func applicationWillTerminate(_ notification: Notification) {
		controller.savePending()
	}

	/// There's no menu-bar item: opening Cycle again (Finder, Spotlight, the Dock) shows
	/// its settings. They're also behind the gear in the switcher.
	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
		-> Bool
	{
		precondition(sender === NSApp, "only Cycle itself is reopened")
		controller.settingsPanel.showStandalone()
		precondition(controller.settingsPanel.isVisible, "reopening shows settings")
		return false
	}

}
