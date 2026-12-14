import Foundation
import RiftCore
import os

/// Keeps the remembered layouts in `layouts.json`, beside `cycle.config`, so they outlive
/// Cycle and restarts.
@MainActor
final class LayoutMemory {
	private let url = ConfigStore.shared.directory.appending(path: "layouts.json")
	private var saveWork: DispatchWorkItem?

	func load() -> [String: RiftLayout<RememberedSlot>] {
		assert(url.lastPathComponent == "layouts.json", "layouts live in their own file")
		guard let data = try? Data(contentsOf: url),
			let file = try? JSONDecoder().decode(LayoutFile.self, from: data)
		else { return [:] }
		assert(file.displays.values.allSatisfy { !$0.paneIDs.isEmpty }, "a layout has a slot")
		return file.displays
	}

	/// Writes `layouts` shortly (several changes in a row write once).
	func save(_ layouts: [String: RiftLayout<RememberedSlot>]) {
		saveWork?.cancel()
		let work = DispatchWorkItem { [url] in
			let encoder = JSONEncoder()
			encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
			do {
				let data = try encoder.encode(LayoutFile(displays: layouts))
				try FileManager.default.createDirectory(
					at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
				try data.write(to: url, options: .atomic)
			} catch {
				Logger.cycle.error("saving layouts to \(url.path) failed: \(error)")
			}
		}
		assert(Thread.isMainThread, "saves are scheduled from the main thread")
		saveWork = work
		assert(!work.isCancelled, "the latest save is the one that runs")
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
	}
}
