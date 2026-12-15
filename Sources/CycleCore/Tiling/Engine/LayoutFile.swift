import Foundation
import RiftCore

/// `layouts.json`: each display's remembered layout, keyed by the display's UUID.
package struct LayoutFile: Codable, Equatable {
	/// The only version this Cycle reads and writes.
	package static let currentVersion = 1

	package var version = Self.currentVersion
	package var displays: [String: RiftLayout<RememberedSlot>] = [:]

	package enum DecodeError: Error, Equatable {
		/// Not JSON, or not shaped like a layout file.
		case malformed(String)
		/// Written by a newer Cycle.
		case unsupportedVersion(Int)
		/// A display with no UUID.
		case emptyDisplayID
		/// A layout that can't be shown.
		case badLayout(LayoutProblem)
	}

	/// Parses the file's bytes. The file can be edited by hand, so every problem is an
	/// error to handle, never an assertion.
	package static func decode(_ data: Data) throws(DecodeError) -> LayoutFile {
		let file: LayoutFile
		do {
			file = try JSONDecoder().decode(LayoutFile.self, from: data)
		} catch {
			throw .malformed(String(describing: error))
		}
		guard file.version == currentVersion else { throw .unsupportedVersion(file.version) }
		guard !file.displays.keys.contains("") else { throw .emptyDisplayID }
		for layout in file.displays.values {
			do throws(LayoutProblem) {
				try layout.check()
			} catch {
				throw .badLayout(error)
			}
		}
		return file
	}

	/// The file's bytes, sorted so a hand edit and a save diff cleanly.
	package func encoded() throws -> Data {
		precondition(version == Self.currentVersion, "Cycle writes only its own version")
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
		let data = try encoder.encode(self)
		precondition(!data.isEmpty, "JSON for an object is never empty")
		return data
	}

	package init(displays: [String: RiftLayout<RememberedSlot>] = [:]) {
		self.displays = displays
	}
}
