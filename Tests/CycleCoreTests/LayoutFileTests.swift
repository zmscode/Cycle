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

	@Test func layoutsRoundTripThroughTheFile() throws {
		try LayoutMemory.write(layouts, to: url)
		#expect(LayoutMemory(url: url).load() == layouts)
	}

	/// Counts the failures it hears of.
	private final class Listener: LayoutMemoryDelegate {
		var errors: [LayoutMemory.SaveError] = []
		func layoutsNotSaved(_ error: LayoutMemory.SaveError) { errors.append(error) }
	}

	@Test func layoutsThatCantBeOpenedAreNeverReplaced() throws {
		try LayoutMemory.write(layouts, to: url)
		let before = try Data(contentsOf: url)
		try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
		let memory = LayoutMemory(url: url)
		let listener = Listener()
		memory.delegate = listener
		#expect(memory.load().isEmpty)
		memory.saveNow([:])
		memory.saveNow([:])
		try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
		#expect(listener.errors == [.protected])
		#expect(try Data(contentsOf: url) == before)
	}

	@Test func aWaitingSaveIsWrittenWhenCycleQuits() throws {
		let memory = LayoutMemory(url: url)
		memory.save(layouts)
		#expect(!FileManager.default.fileExists(atPath: url.path))
		memory.savePending()
		#expect(LayoutMemory(url: url).load() == layouts)
	}

	@Test func aFailedSaveIsReported() throws {
		// A file where the folder should be: nothing can be written inside it.
		let blocked = folder.appending(path: "blocked")
		try Data().write(to: blocked)
		let memory = LayoutMemory(url: blocked.appending(path: "layouts.json"))
		let listener = Listener()
		memory.delegate = listener
		memory.saveNow(layouts)
		#expect(listener.errors.count == 1)
		guard case .writing = listener.errors.first else {
			Issue.record("expected a writing error, got \(listener.errors)")
			return
		}
	}

	@Test func aSaveThatWorksReportsNothing() {
		let memory = LayoutMemory(url: url)
		let listener = Listener()
		memory.delegate = listener
		memory.saveNow(layouts)
		#expect(listener.errors.isEmpty)
		#expect(memory.load() == layouts)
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
