import Foundation
import RiftCore
import os

/// Hears how saving the remembered layouts went.
@MainActor
package protocol LayoutMemoryDelegate: AnyObject {
	/// The layouts are only in memory: they're lost if Cycle quits before a save works.
	func layoutsNotSaved(_ error: LayoutMemory.SaveError)
}

/// Keeps the remembered layouts in `layouts.json`, beside `cycle.config`, so they outlive
/// Cycle and restarts.
@MainActor
package final class LayoutMemory {
	/// A save waits this long, so several changes in a row write once.
	package static let saveDelay: TimeInterval = 0.5

	package enum SaveError: Error, Equatable {
		/// The layouts couldn't be turned into JSON.
		case encoding(String)
		/// The folder or the file couldn't be written (permissions, a full disk).
		case writing(String)
		/// The file there couldn't be read, so it isn't replaced.
		case protected
	}

	package weak var delegate: (any LayoutMemoryDelegate)?
	package let url: URL
	private var saveWork: DispatchWorkItem?
	/// The layouts waiting to be saved.
	private var pending: [String: RiftLayout<RememberedSlot>]?
	/// The file has layouts that couldn't be read or moved aside: saving would lose them.
	private var isProtected = false
	/// The last save failed. The delegate hears of the first failure in a row.
	private var isFailing = false

	package init(url: URL) {
		precondition(url.isFileURL, "layouts are kept in a file on disk")
		self.url = url
	}

	/// The remembered layouts, or none when there's no file yet. A file that can't be read
	/// or parsed is logged and moved aside to `layouts.json.corrupt`, so the next save
	/// doesn't overwrite what the user might still recover; if it can't be moved, nothing is
	/// saved over it.
	package func load() -> [String: RiftLayout<RememberedSlot>] {
		let data: Data
		do {
			data = try Data(contentsOf: url)
		} catch let error as CocoaError where error.code == .fileReadNoSuchFile {
			return [:]
		} catch {
			Logger.cycle.error("reading layouts from \(self.url.path) failed: \(error)")
			isProtected = true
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
		pending = layouts
		saveWork?.cancel()
		let work = DispatchWorkItem { [weak self] in
			MainActor.assumeIsolated { self?.savePending() }
		}
		saveWork = work
		precondition(!work.isCancelled, "the latest save is the one that runs")
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: work)
	}

	/// Saves now whatever is waiting to be saved (Cycle is quitting, or the wait is over).
	package func savePending() {
		guard let layouts = pending else { return }
		saveNow(layouts)
		precondition(pending == nil, "nothing waits once written")
	}

	/// Saves `layouts` now, telling the delegate when saving starts to fail.
	package func saveNow(_ layouts: [String: RiftLayout<RememberedSlot>]) {
		precondition(Thread.isMainThread, "saves run on the main thread")
		saveWork?.cancel()
		saveWork = nil
		pending = nil
		do throws(SaveError) {
			// Gone since: there's nothing left to protect.
			if isProtected, !FileManager.default.fileExists(atPath: url.path) {
				isProtected = false
			}
			guard !isProtected else { throw .protected }
			try Self.write(layouts, to: url)
			isFailing = false
		} catch {
			Logger.cycle.error("saving layouts to \(self.url.path) failed: \(error)")
			let isNew = !isFailing
			isFailing = true
			if isNew { delegate?.layoutsNotSaved(error) }
		}
	}

	/// Writes `layouts` to `url`. Encoding runs first, so a failure leaves the old file as it
	/// was.
	package static func write(
		_ layouts: [String: RiftLayout<RememberedSlot>], to url: URL
	) throws(SaveError) {
		precondition(url.isFileURL, "layouts are kept in a file on disk")
		let data: Data
		do {
			data = try LayoutFile(displays: layouts).encoded()
		} catch {
			throw .encoding(String(describing: error))
		}
		do {
			try FileManager.default.createDirectory(
				at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
			try data.write(to: url, options: .atomic)
		} catch {
			throw .writing(String(describing: error))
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
			isProtected = true
		}
	}
}
