import Foundation

/// Everything in `cycle.config`: the switcher's settings and tiling's. Hand-editable JSON;
/// a missing or unreadable value falls back to its default rather than failing the file.
package struct CycleConfig: Codable, Equatable {
	package var switcher = SwitcherConfig()
	package var tiling = TilingConfig()

	package init() {}

	package init(from decoder: Decoder) throws {
		let container = try LenientContainer(decoder, keyedBy: CodingKeys.self)
		switcher = container.value(.switcher, default: SwitcherConfig())
		tiling = container.value(.tiling, default: TilingConfig())
	}

	/// Why the file couldn't be read at all.
	package enum DecodeError: Error, Equatable {
		/// Not JSON, or JSON that isn't an object.
		case malformed(String)
	}

	/// Reads `cycle.config`'s bytes. Values that can't be read fall back to their defaults
	/// and are listed in `issues`; only a file that isn't a JSON object fails.
	package static func decode(_ data: Data) throws(DecodeError) -> (
		config: CycleConfig, issues: [String]
	) {
		let issues = ConfigIssues()
		let decoder = JSONDecoder()
		decoder.userInfo[ConfigIssues.key] = issues
		let config: CycleConfig
		do {
			config = try decoder.decode(CycleConfig.self, from: data)
		} catch {
			throw .malformed(String(describing: error))
		}
		let found = issues.all
		precondition(found.count <= ConfigIssues.countMax, "the issue list is bounded")
		return (config, found)
	}
}
