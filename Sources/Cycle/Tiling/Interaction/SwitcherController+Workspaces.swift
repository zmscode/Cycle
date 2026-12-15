import AppKit
import CycleCore

/// Requests from the `cycle` command line, handed over by a second copy of Cycle (see
/// `RemoteRequest`): apply a workspace, open settings.
extension SwitcherController {
	func listenForRemoteRequests() {
		let center = DistributedNotificationCenter.default()
		precondition(RemoteRequest.applyWorkspace != RemoteRequest.openSettings, "requests differ")
		center.addObserver(forName: RemoteRequest.applyWorkspace, object: nil, queue: .main) {
			[weak self] note in
			guard let name = note.object as? String else { return }
			MainActor.assumeIsolated { self?.applyWorkspace(named: name) }
		}
		center.addObserver(forName: RemoteRequest.openSettings, object: nil, queue: .main) {
			[weak self] _ in
			MainActor.assumeIsolated { self?.settingsPanel.showStandalone() }
		}
		precondition(Thread.isMainThread, "requests are handled on the main thread")
	}

	/// Applies the saved workspace called `name` (ignoring case), if there is one.
	func applyWorkspace(named name: String) {
		// The name comes from another process, so it can be anything.
		guard !name.isEmpty, let workspace = tiling.workspace(named: name) else {
			FileHandle.standardError.write(Data("Cycle: no workspace named \(name)\n".utf8))
			return
		}
		precondition(workspace.name.caseInsensitiveCompare(name) == .orderedSame, "the one named")
		applyWorkspace(workspace)
	}

	/// Applies `workspace`, saying so if some of its displays aren't connected.
	func applyWorkspace(_ workspace: Workspace) {
		displaysSkipped(tiling.apply(workspace), of: workspace)
	}
}

extension SwitcherController: MenuBarItemDelegate {
	func openSettings() { settingsPanel.showStandalone() }
}
