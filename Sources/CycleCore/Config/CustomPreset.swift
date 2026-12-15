import Foundation
import RiftCore

/// A preset made in the editor, as `cycle.config` keeps it: a name and a Rift tree of
/// slots numbered from 0.
package struct CustomPreset: Codable, Equatable, Identifiable {
	/// `custom-<uuid>`, the name the presets list uses for it.
	package var id: String
	package var name: String
	package var layout: RiftLayout<Int>

	package static func newID() -> String {
		"custom-" + UUID().uuidString.lowercased()
	}

	/// The preset as read from a file, which can be edited by hand: its layout has to be one
	/// that can be shown. A missing name gets one, and a missing or repeated ID a new one.
	package func checked(taken: inout Set<String>) throws(LayoutProblem) -> CustomPreset {
		try layout.check()
		var result = self
		result.name = name.singleLine
		if result.name.isEmpty { result.name = "Custom" }
		if id.isEmpty || taken.contains(id) { result.id = Self.newID() }
		taken.insert(result.id)
		precondition(!result.name.isEmpty && !result.id.isEmpty, "a preset has a name and an ID")
		return result
	}

	package init(id: String, name: String, layout: RiftLayout<Int>) {
		self.id = id
		self.name = name
		self.layout = layout
	}
}
