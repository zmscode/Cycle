import CycleCore
import Foundation
import Testing

/// Checks `cycle.config` on disk: changes are saved, settings that can't be read are never
/// overwritten, and a save that fails is reported once and tried again.
@MainActor @Suite struct ConfigStoreTests {
	let folder: URL
	var url: URL { folder.appending(path: "cycle.config") }
	var copy: URL { folder.appending(path: "cycle.config.corrupt") }

	init() throws {
		folder = FileManager.default.temporaryDirectory
			.appending(path: "cycle-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
	}

	private final class Listener: ConfigStoreDelegate {
		var failures = 0
		func configChangedOutside() {}
		func configNotSaved() { failures += 1 }
	}

	func setMode(_ mode: Int, _ target: URL) throws {
		try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: target.path)
	}

	@Test func aChangeIsThereAfterARestart() throws {
		try Data("{}".utf8).write(to: url)
		let store = ConfigStore(directory: folder)
		store.update { $0.tiling.gap = 3 }
		store.savePending()
		#expect(ConfigStore(directory: folder).config.tiling.gap == 3)
		#expect(!FileManager.default.fileExists(atPath: copy.path))
	}

	@Test func nothingIsWrittenWithNothingToSave() throws {
		try Data("{}".utf8).write(to: url)
		ConfigStore(directory: folder).savePending()
		#expect(try Data(contentsOf: url) == Data("{}".utf8))
	}

	@Test(arguments: ["not json", #"{"tiling": {"gap": "wide"}}"#])
	func whatCantBeReadIsCopiedBeforeSavingOverIt(text: String) throws {
		try Data(text.utf8).write(to: url)
		let store = ConfigStore(directory: folder)
		store.update { $0.tiling.margin = 3 }
		store.savePending()
		#expect(try Data(contentsOf: copy) == Data(text.utf8))
		#expect(ConfigStore(directory: folder).config.tiling.margin == 3)
	}

	@Test func aFileThatCantBeOpenedIsNeverReplaced() throws {
		let text = Data(#"{"tiling": {"gap": 7}}"#.utf8)
		try text.write(to: url)
		try setMode(0o000, url)
		let store = ConfigStore(directory: folder)
		let listener = Listener()
		store.delegate = listener
		store.update { $0.tiling.gap = 3 }
		store.savePending()
		try setMode(0o600, url)
		#expect(try Data(contentsOf: url) == text)
		#expect(store.config.tiling.gap == 3)
		#expect(listener.failures == 1)
	}

	@Test func aFailedSaveIsReportedOnceAndTriedAgain() throws {
		try Data("{}".utf8).write(to: url)
		let store = ConfigStore(directory: folder)
		let listener = Listener()
		store.delegate = listener
		try setMode(0o500, folder)
		store.update { $0.tiling.gap = 3 }
		store.savePending()
		store.savePending()
		#expect(listener.failures == 1)
		#expect(store.isFailing)
		try setMode(0o700, folder)
		store.savePending()
		#expect(!store.isFailing)
		#expect(ConfigStore(directory: folder).config.tiling.gap == 3)
	}
}
