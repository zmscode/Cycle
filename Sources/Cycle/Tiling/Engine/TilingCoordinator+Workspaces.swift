import AppKit
import CycleCore
import RiftCore
import os

/// Workspaces: the remembered layouts of every display, saved under a name and put back
/// later. Applying one opens the apps it needs that aren't running, then tiles their
/// windows as they appear, matched the way remembered layouts are (window id, then app and
/// title, then app). A display that isn't connected is skipped. Each display it lays out
/// is one undo step.
extension TilingCoordinator {
	/// The layouts now, as a workspace named `name`; nil when nothing is tiled.
	func captureWorkspace(named name: String) -> Workspace? {
		let displays = store.remembered.filter { !$0.value.paneIDs.isEmpty }
		guard
			displays.values.contains(where: { tree in
				tree.paneIDs.contains { if case .window = $0 { true } else { false } }
			})
		else { return nil }
		precondition(!name.isEmpty, "a workspace has a name")
		precondition(!displays.isEmpty, "a workspace lays out a display")
		return Workspace(name: name, displays: displays)
	}

	/// Lays out every connected display in `workspace`. Returns how many of its displays
	/// aren't connected (and were skipped).
	@discardableResult
	func apply(_ workspace: Workspace) -> Int {
		let connected = workspace.displays.filter { NSScreen.screen(uuid: $0.key) != nil }
		precondition(connected.count <= workspace.displays.count, "only the workspace's displays")
		for (display, tree) in connected {
			record(display, label: workspace.name)
			store.replace(tree, for: display)
		}
		keepTiledOnly()
		for display in connected.keys {
			precondition(store.remembered[display] != nil, "each display has its new layout")
			delegate?.layoutChanged(display, store.layout(for: display))
		}
		// Apps already open are looked through now and as they open windows; apps opened
		// now, once they've launched.
		launchMissingApps(for: workspace)
		awaitAwayApps(force: true, among: Set(workspace.bundleIDs))
		loader.load(includeWindowless: false) { [weak self] snapshot in
			MainActor.assumeIsolated { self?.restore(from: snapshot.windows, force: true) }
		}
		return workspace.displays.count - connected.count
	}

	/// The workspace named `name` (ignoring case), from `cycle.config`.
	func workspace(named name: String) -> Workspace? {
		settings.tilingWorkspaces.first {
			$0.name.compare(name, options: .caseInsensitive) == .orderedSame
		}
	}

	/// Opens the workspace's apps that aren't running. Each is awaited until it has launched,
	/// or until opening it fails.
	private func launchMissingApps(for workspace: Workspace) {
		precondition(
			Set(workspace.bundleIDs).count == workspace.bundleIDs.count, "each app opens once")
		precondition(Thread.isMainThread, "apps are opened from the main thread")
		for bundleID in workspace.bundleIDs
		where NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
			guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
			else { continue }
			let configuration = NSWorkspace.OpenConfiguration()
			configuration.activates = false
			workspaceLaunches.insert(bundleID)
			NSWorkspace.shared.openApplication(at: url, configuration: configuration) {
				[weak self] _, error in
				guard let error else { return }
				Logger.cycle.error("opening \(bundleID) failed: \(error)")
				DispatchQueue.main.async {
					MainActor.assumeIsolated { _ = self?.workspaceLaunches.remove(bundleID) }
				}
			}
		}
	}
}
