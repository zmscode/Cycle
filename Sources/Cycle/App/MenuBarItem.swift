import AppKit
import CycleCore

/// Does what's picked from the menu bar icon's menu.
@MainActor
protocol MenuBarItemDelegate: AnyObject {
	func openSettings()
	func applyWorkspace(_ workspace: Workspace)
}

/// Cycle's icon in the menu bar (turned off in settings): its menu opens settings, applies
/// a workspace, opens `cycle.config`, and quits. Without it, settings are behind the gear
/// beside the switcher, `cycle --settings`, or opening Cycle again.
@MainActor
final class MenuBarItem: NSObject, NSMenuDelegate {
	private var item: NSStatusItem?
	private let settings: Settings
	weak var delegate: (any MenuBarItemDelegate)?

	init(settings: Settings) {
		self.settings = settings
	}

	/// Shows or removes the icon to match the setting.
	func update() {
		if settings.showMenuBarIcon {
			guard item == nil else { return }
			let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
			item.button?.image = NSImage(
				systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "Cycle")
			item.button?.image?.isTemplate = true
			item.button?.toolTip = "Cycle"
			let menu = NSMenu()
			menu.delegate = self
			item.menu = menu
			self.item = item
			precondition(menu.delegate === self, "the menu is built when it opens")
		} else if let item {
			NSStatusBar.system.removeStatusItem(item)
			self.item = nil
		}
		precondition((item != nil) == settings.showMenuBarIcon, "the icon matches the setting")
	}

	/// Built fresh each time it opens, so the workspaces are current.
	func menuNeedsUpdate(_ menu: NSMenu) {
		menu.removeAllItems()
		let settingsItem = ClosureMenuItem("Settings…", systemImage: "gearshape") { [weak self] in
			self?.delegate?.openSettings()
		}
		settingsItem.keyEquivalent = ","
		menu.addItem(settingsItem)

		let workspaces = settings.tilingWorkspaces
		if !workspaces.isEmpty {
			let item = NSMenuItem(title: "Apply Workspace", action: nil, keyEquivalent: "")
			item.image = NSImage(
				systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)
			let submenu = NSMenu()
			// Off for a workspace with none of its displays here: picking it would do nothing.
			submenu.autoenablesItems = false
			for workspace in workspaces {
				let item = ClosureMenuItem(workspace.name) { [weak self] in
					self?.delegate?.applyWorkspace(workspace)
				}
				item.isEnabled = workspace.displays.keys.contains {
					NSScreen.screen(uuid: $0) != nil
				}
				submenu.addItem(item)
			}
			item.submenu = submenu
			menu.addItem(item)
		}
		menu.addItem(
			ClosureMenuItem("Open cycle.config", systemImage: "doc.text") { [settings] in
				settings.store.openInEditor()
			})

		menu.addItem(.separator())
		let quit = ClosureMenuItem("Quit Cycle") { NSApp.terminate(nil) }
		quit.keyEquivalent = "q"
		menu.addItem(quit)
		precondition(menu.items.count >= 4, "settings, the config, a separator and quit")
		precondition(menu.items.last === quit, "Quit is last")
	}
}
