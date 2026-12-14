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

	package init(id: String, name: String, layout: RiftLayout<Int>) {
		self.id = id
		self.name = name
		self.layout = layout
	}
}
