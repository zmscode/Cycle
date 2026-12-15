import CycleCore

/// A file Cycle keeps.
enum UnsavedFile: String, CaseIterable {
	case settings
	case layouts
}

/// Problems found while no session was open to show them.
struct UntoldProblems {
	/// Files only in memory, lost if Cycle quits before a save works.
	var unsaved: Set<UnsavedFile> = []
	/// The last workspace applied without all of its displays.
	var skippedDisplays: String?

	/// One line about all of them; nil when there are none.
	var summary: String? {
		let files = UnsavedFile.allCases.filter(unsaved.contains).map(\.rawValue)
		let saving =
			files.isEmpty ? nil : "Couldn't save \(files.joined(separator: " and ")) to disk"
		let parts = [saving, skippedDisplays].compactMap(\.self)
		precondition(files.count == unsaved.count, "every file is named")
		return parts.isEmpty ? nil : parts.joined(separator: " · ")
	}
}

/// Telling the user what went wrong: now if a session is open, else when the next one is.
extension SwitcherController {
	func saveFailed(_ file: UnsavedFile) {
		untoldProblems.unsaved.insert(file)
		tellProblems()
	}

	/// `workspace` was applied, but `count` of its displays aren't connected.
	func displaysSkipped(_ count: Int, of workspace: Workspace) {
		guard count > 0 else { return }
		precondition(count <= workspace.displays.count, "only its own displays are skipped")
		let displays = count == 1 ? "1 display" : "\(count) displays"
		untoldProblems.skippedDisplays = "\(workspace.name): \(displays) not connected"
		tellProblems()
	}

	func tellProblems() {
		guard isActive, panelFrame != nil, let summary = untoldProblems.summary else { return }
		untoldProblems = UntoldProblems()
		precondition(untoldProblems.summary == nil, "each problem is told once")
		showNotice(summary, offersUndo: false, isProblem: true)
	}
}
