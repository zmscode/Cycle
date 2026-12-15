import Foundation
import RiftCore

/// A named set of windows and where they go, across every display: the remembered layouts
/// as they were when it was saved, keyed by display UUID. Applying it lays those displays
/// out again, opening apps that aren't running and tiling their windows as they appear.
package struct Workspace: Codable, Equatable, Identifiable {
	package var id: String
	package var name: String
	package var displays: [String: RiftLayout<RememberedSlot>]

	private static func newID() -> String { "workspace-" + UUID().uuidString.lowercased() }

	/// The workspace as read from a file, which can be edited by hand: it needs a display, and
	/// layouts that can be shown together. A missing name gets one, and a missing or repeated
	/// ID a new one.
	package func checked(taken: inout Set<String>) throws(LayoutProblem) -> Workspace {
		guard !displays.isEmpty else { throw .noDisplays }
		for layout in displays.values { try layout.check() }
		let windows = windows
		guard Set(windows).count == windows.count else { throw .repeatedWindow }
		var result = self
		result.name = name.singleLine
		if result.name.isEmpty { result.name = "Workspace" }
		if id.isEmpty || taken.contains(id) { result.id = Self.newID() }
		taken.insert(result.id)
		precondition(!result.name.isEmpty && !result.id.isEmpty, "it has a name and an ID")
		return result
	}

	package init(name: String, displays: [String: RiftLayout<RememberedSlot>]) {
		id = Self.newID()
		self.name = name
		self.displays = displays
	}

	/// Every window it lays out.
	package var windows: [RememberedWindow] {
		displays.values.flatMap(\.paneIDs).compactMap { slot in
			if case .window(let window) = slot { window } else { nil }
		}
	}

	/// The apps it needs, by bundle id.
	package var bundleIDs: Set<String> {
		Set(windows.map(\.bundleID).filter { !$0.isEmpty })
	}
}
