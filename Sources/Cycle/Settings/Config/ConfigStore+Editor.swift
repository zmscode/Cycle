import AppKit
import CycleCore

extension ConfigStore {
	/// Opens the file in the app registered for it, else Zed (".config" usually has no
	/// owner).
	@MainActor
	func openInEditor() {
		// Anything waiting to be saved goes in first.
		savePending()
		precondition(url.isFileURL, "the editor opens a file on disk")
		let workspace = NSWorkspace.shared
		if workspace.urlForApplication(toOpen: url) != nil {
			workspace.open(url)
		} else if let editor = workspace.urlForApplication(
			withBundleIdentifier: "dev.zed.Zed")
		{
			workspace.open(
				[url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
		}
	}
}
