import CycleCore
import Foundation
import Testing

/// Checks reading `cycle.config` from hand-edited JSON: an empty object is all defaults,
/// a bad value falls back and is reported by its path, unknown keys are ignored, a file
/// that isn't a JSON object fails, and a config round-trips through its own encoding.
@Suite struct ConfigDecodingTests {
	func decode(_ json: String) throws -> (config: CycleConfig, issues: [String]) {
		try CycleConfig.decode(Data(json.utf8))
	}

	@Test func anEmptyObjectIsAllDefaults() throws {
		let (config, issues) = try decode("{}")
		#expect(config == CycleConfig())
		#expect(issues.isEmpty)
	}

	@Test func aBadValueFallsBackAndIsReported() throws {
		let (config, issues) = try decode(#"{"tiling": {"gap": "wide", "margin": 4}}"#)
		#expect(config.tiling.gap == TilingConfig().gap)
		#expect(config.tiling.margin == 4)
		#expect(issues.count == 1)
		#expect(issues.first?.hasPrefix("tiling.gap:") == true)
	}

	@Test func spacingOfAnySizeIsBroughtIntoRange() throws {
		let (config, _) = try decode(#"{"tiling": {"gap": 1e300, "margin": -8}}"#)
		#expect(config.tiling.gap == TilingOptions.spacingRange.upperBound)
		#expect(config.tiling.margin == 0)
	}

	@Test func aWholeSectionOfTheWrongTypeFallsBack() throws {
		let (config, issues) = try decode(#"{"switcher": [1, 2]}"#)
		#expect(config.switcher == SwitcherConfig())
		#expect(issues.first?.hasPrefix("switcher:") == true)
	}

	@Test func nullIsTheDefault() throws {
		let (config, issues) = try decode(#"{"switcher": {"panelDelay": null}}"#)
		#expect(config.switcher.panelDelay == SwitcherConfig().panelDelay)
		#expect(issues.isEmpty)
	}

	@Test func unknownKeysAreIgnored() throws {
		let (config, issues) = try decode(#"{"future": true, "tiling": {"wobble": 3}}"#)
		#expect(config == CycleConfig())
		#expect(issues.isEmpty)
	}

	@Test(arguments: ["", "not json", "[]", "42", #"{"tiling": "#])
	func aFileThatIsntAnObjectFails(text: String) {
		#expect(throws: CycleConfig.DecodeError.self) { try decode(text) }
	}

	@Test func manyBadValuesAreReportedUpToTheLimit() throws {
		let presets = (0..<100).map { _ in #"{"id": 1}"# }.joined(separator: ",")
		let (_, issues) = try decode(#"{"tiling": {"customPresets": [\#(presets)]}}"#)
		#expect(issues.count <= ConfigIssues.countMax)
	}

	@Test func aConfigRoundTrips() throws {
		var config = CycleConfig()
		config.tiling.gap = 4
		config.switcher.showPreviews = false
		let data = try JSONEncoder().encode(config)
		#expect(try CycleConfig.decode(data).config == config)
	}
}
