import CycleCore

/// A file Cycle keeps.
enum UnsavedFile: String, CaseIterable {
	case settings
	case layouts
}

/// Telling the user that something is only in memory, and will be lost when Cycle quits.
extension SwitcherController {
	/// `file` couldn't be saved. Said now if a session is open, else when the next one is.
	func saveFailed(_ file: UnsavedFile) {
		unreportedSaveFailures.insert(file)
		precondition(
			unreportedSaveFailures.count <= UnsavedFile.allCases.count, "each file is named once")
		if isActive, panelFrame != nil { reportSaveFailures() }
	}

	func reportSaveFailures() {
		let files = UnsavedFile.allCases.filter(unreportedSaveFailures.contains)
		guard !files.isEmpty else { return }
		precondition(isActive, "notices show during a session")
		unreportedSaveFailures = []
		let names = files.map(\.rawValue).joined(separator: " and ")
		showNotice("Couldn't save \(names) to disk", offersUndo: false)
	}
}
