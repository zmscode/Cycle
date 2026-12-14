import Foundation
import RiftCore
import os

/// Keeps the remembered layouts in `layouts.json`, beside `cycle.config`, so they outlive
/// Cycle and restarts.
@MainActor
package final class LayoutMemory {
	/// A save waits this long, so several changes in a row write once.
	package static let saveDelay: TimeInterval = 0.5

	package let url: URL
	private var saveWork: DispatchWorkItem?

	package init(url: URL) {
		precondition(url.isFileURL, "layouts are kept in a file on disk")
		self.url = url
	}

	/// The remembered layouts, or none when there's no file yet. A file that can't be read
	/// or parsed is logged and moved aside to `layouts.json.corrupt`, so the next save
	/// doesn't overwrite what the user might still recover.
	package func load() -> [String: RiftLayout<RememberedSlot>] {
		let data: Data
		do {
			data = try Data(contentsOf: url)
		} catch let error as CocoaError where error.code == .fileReadNoSuchFile {
			return [:]
		} catch {
			Logger.cycle.error("reading layouts from \(self.url.path) failed: \(error)")
			return [:]
		}
		do {
			let file = try LayoutFile.decode(data)
			precondition(file.version == LayoutFile.currentVersion, "decode checked the version")
			return file.displays
		} catch {
			Logger.cycle.error("layouts in \(self.url.path) are unreadable: \(error)")
			setAside()
			return [:]
		}
	}

	/// Writes `layouts` shortly (several changes in a row write once).
	package func save(_ layouts: [String: RiftLayout<RememberedSlot>]) {
		precondition(Thread.isMainThread, "saves are scheduled from the main thread")
		saveWork?.cancel()
		let work = DispatchWorkItem { [url] in Self.write(layouts, to: url) }
		saveWork = work
		precondition(!work.isCancelled, "the latest save is the one that runs")
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: work)
	}

	/// Writes `layouts` now. Encoding runs first, so a failure leaves the old file as it was.
	package static func write(_ layouts: [String: RiftLayout<RememberedSlot>], to url: URL) {
		precondition(url.isFileURL, "layouts are kept in a file on disk")
		do {
			let data = try LayoutFile(displays: layouts).encoded()
			try FileManager.default.createDirectory(
				at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
			try data.write(to: url, options: .atomic)
		} catch {
			Logger.cycle.error("saving layouts to \(url.path) failed: \(error)")
		}
	}

	private func setAside() {
		let aside = url.appendingPathExtension("corrupt")
		precondition(aside != url, "the bad file goes beside the real one")
		do {
			if FileManager.default.fileExists(atPath: aside.path) {
				try FileManager.default.removeItem(at: aside)
			}
			try FileManager.default.moveItem(at: url, to: aside)
		} catch {
			Logger.cycle.error("moving bad layouts aside failed: \(error)")
		}
	}
}
