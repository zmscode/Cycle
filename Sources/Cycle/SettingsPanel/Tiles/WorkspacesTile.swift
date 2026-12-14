import SwiftUI

/// Workspaces: save the layouts of every display under a name, and put them back later
/// (opening any apps that aren't running). Also `Cycle --workspace <name>`.
struct WorkspacesTile: View {
	@Bindable var settings: MenuSettings
	/// The current layouts as a workspace with this name; nil when nothing is tiled.
	let capture: (String) -> Workspace?
	/// Applies a workspace; returns how many of its displays aren't connected.
	let apply: (Workspace) -> Int

	@State private var name = ""
	@State private var note: String?
	@FocusState private var nameFocused: Bool

	var body: some View {
		ControlTile {
			VStack(alignment: .leading, spacing: 8) {
				Text("Workspaces").font(.callout.bold())
				if settings.tilingWorkspaces.isEmpty {
					Text("Save how every display is tiled now, to put it back later.")
						.font(.caption2)
						.foregroundStyle(.secondary)
						.fixedSize(horizontal: false, vertical: true)
				}
				ForEach(settings.tilingWorkspaces) { workspace in
					WorkspaceRow(
						workspace: workspace, onApply: { applyWorkspace(workspace) },
						onDelete: { delete(workspace) })
				}
				saveRow
				if let note {
					Text(note)
						.font(.caption2)
						.foregroundStyle(.secondary)
						.transition(.opacity)
				}
			}
		}
		.onChange(of: nameFocused) { _, focused in settings.isEditingText = focused }
		.onDisappear { settings.isEditingText = false }
	}

	private var saveRow: some View {
		assert(!defaultName.isEmpty, "a workspace always has a name to save under")
		let shownName = trimmedName.isEmpty ? defaultName : trimmedName
		assert(!shownName.isEmpty, "the help names the workspace")
		return HStack(spacing: 6) {
			TextField(defaultName, text: $name)
				.textFieldStyle(.plain)
				.font(.callout)
				.focused($nameFocused)
				.onSubmit(save)
				.padding(.horizontal, 10)
				.padding(.vertical, 4)
				.background(.black.opacity(0.25), in: .capsule)
				.overlay {
					Capsule().strokeBorder(nameFocused ? Theme.Colors.mark : .white.opacity(0.12))
				}
			Button("Save Current", action: save)
				.buttonStyle(EditorButtonStyle())
				.help("Save how every display is tiled now as “\(shownName)”")
		}
	}

	private var trimmedName: String {
		name.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	/// The name used when none is typed: "Workspace 1", "Workspace 2"…, the first free.
	private var defaultName: String {
		let taken = Set(settings.tilingWorkspaces.map { $0.name.lowercased() })
		let number = (1...).first { !taken.contains("workspace \($0)") } ?? 1
		return "Workspace \(number)"
	}

	/// Saves the current layouts; a workspace with the same name is replaced.
	private func save() {
		let name = trimmedName.isEmpty ? defaultName : trimmedName
		assert(!name.isEmpty, "a workspace has a name")
		guard var workspace = capture(name) else { return show("Nothing is tiled yet") }
		var workspaces = settings.tilingWorkspaces
		if let index = workspaces.firstIndex(where: {
			$0.name.compare(name, options: .caseInsensitive) == .orderedSame
		}) {
			workspace.id = workspaces[index].id
			workspaces[index] = workspace
		} else {
			workspaces.append(workspace)
		}
		assert(workspaces.contains { $0.id == workspace.id }, "the workspace is kept")
		settings.tilingWorkspaces = workspaces
		self.name = ""
		nameFocused = false
		show("Saved \(name)")
	}

	private func applyWorkspace(_ workspace: Workspace) {
		let skipped = apply(workspace)
		assert(skipped >= 0, "a count of displays")
		assert(skipped <= workspace.displays.count, "only the workspace's displays are skipped")
		let displays = skipped == 1 ? "1 display" : "\(skipped) displays"
		let applied = "Applied \(workspace.name)"
		show(skipped == 0 ? applied : "\(applied) · \(displays) not connected")
	}

	private func delete(_ workspace: Workspace) {
		settings.tilingWorkspaces.removeAll { $0.id == workspace.id }
		show("Deleted \(workspace.name)")
	}

	/// Shows what happened until the next action, and has VoiceOver read it.
	private func show(_ text: String) {
		assert(!text.isEmpty, "a note says something")
		withAnimation { note = text }
		assert(!text.contains("\n"), "a note is one line")
		NSAccessibility.post(
			element: NSApp as Any, notification: .announcementRequested,
			userInfo: [
				.announcement: text,
				.priority: NSAccessibilityPriorityLevel.high.rawValue,
			])
	}
}
