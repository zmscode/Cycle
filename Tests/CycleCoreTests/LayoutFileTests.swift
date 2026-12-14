import CycleCore
import Foundation
import RiftCore
import Testing

/// Checks `layouts.json`: layouts round-trip through a real file, a missing file is empty,
/// and a corrupt or newer file is refused, reported and moved aside rather than lost.
@MainActor @Suite struct LayoutFileTests {
	let folder: URL

	init() throws {
		folder = FileManager.default.temporaryDirectory
			.appending(path: "cycle-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	var url: URL { folder.appending(path: "layouts.json") }

	let layouts: [String: RiftLayout<RememberedSlot>] = [
		"display-a": evenRow([
			.window(RememberedWindow(windowID: 1, bundleID: "com.a", title: "One")),
			.empty(slot: 1),
		])
	]

	@Test func layoutsRoundTripThroughTheFile() {
		LayoutMemory.write(layouts, to: url)
		#expect(LayoutMemory(url: url).load() == layouts)
	}

	@Test func aMissingFileIsNoLayouts() {
		#expect(LayoutMemory(url: url).load().isEmpty)
	}

	@Test func aCorruptFileIsMovedAside() throws {
		try Data("{ nope".utf8).write(to: url)
		#expect(LayoutMemory(url: url).load().isEmpty)
		#expect(!FileManager.default.fileExists(atPath: url.path))
		#expect(FileManager.default.fileExists(atPath: url.path + ".corrupt"))
	}

	@Test func aNewerVersionIsRefused() throws {
		let data = Data(#"{"version": 2, "displays": {}}"#.utf8)
		#expect(throws: LayoutFile.DecodeError.unsupportedVersion(2)) {
			try LayoutFile.decode(data)
		}
	}

	@Test func anEmptyDisplayIDIsRefused() throws {
		var file = LayoutFile()
		file.displays[""] = .pane(.empty(slot: 0))
		let data = try file.encoded()
		#expect(throws: LayoutFile.DecodeError.emptyDisplayID) { try LayoutFile.decode(data) }
	}
}
