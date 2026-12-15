import Foundation
import System
import os

/// Hears about hand edits to `cycle.config`.
@MainActor
package protocol ConfigStoreDelegate: AnyObject {
	/// The file changed outside Cycle, and the config now holds the edit.
	func configChangedOutside()
	/// The settings are only in memory: they're lost if Cycle quits before a save works.
	func configNotSaved()
}

/// Reads and writes `cycle.config` (in `$XDG_CONFIG_HOME/cycle`, else `~/.config/cycle`).
/// Changes made in the app are written back shortly after; edits made to the file by hand
/// are picked up while Cycle runs. On first run the file is created from the settings
/// Cycle used to keep in UserDefaults.
///
/// P9 exception: this class MAY be `@unchecked Sendable`, because previews read the config off
/// the main thread and Swift can't check a lock. After `init`, `current`, `lastData` and
/// `isUnsaved` MUST be used only behind `lock`, and everything else that changes only on main.
package final class ConfigStore: @unchecked Sendable {
	/// The folder holding `cycle.config` and Cycle's other files (remembered layouts).
	package let directory: URL
	package let url: URL
	/// Told on main after the file was changed by something other than Cycle.
	package weak var delegate: (any ConfigStoreDelegate)?

	private let lock = NSLock()
	private var current: CycleConfig
	/// The bytes last read or written, so Cycle's own writes aren't taken for edits.
	private var lastData: Data?
	/// The config has changes the file doesn't. Behind `lock`.
	private var isUnsaved = false
	/// The file has settings that couldn't be read or copied aside: saving would lose them.
	private var isProtected = false
	/// The last save failed.
	package private(set) var isFailing = false
	private var saveWork: DispatchWorkItem?
	private var directorySource: DispatchSourceFileSystemObject?
	private var fileSource: DispatchSourceFileSystemObject?

	package var config: CycleConfig {
		lock.withLock { current }
	}

	/// `$XDG_CONFIG_HOME/cycle`, else `~/.config/cycle`.
	package static var defaultDirectory: URL {
		let base =
			ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map {
				URL(fileURLWithPath: $0, isDirectory: true)
			}
			?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config")
		return base.appending(path: "cycle", directoryHint: .isDirectory)
	}

	/// The store for `cycle.config` in `directory`. The app makes one, at launch.
	package init(directory: URL) {
		self.directory = directory
		url = directory.appending(path: "cycle.config")
		precondition(url.isFileURL, "the config is a file on disk")
		precondition(
			url.deletingLastPathComponent() == directory, "the config is in Cycle's folder")
		do {
			let data = try Data(contentsOf: url)
			let found = Self.read(data, from: url)
			current = found.config ?? CycleConfig()
			isProtected = !found.isCopied
			lastData = data
		} catch let error as CocoaError where error.code == .fileReadNoSuchFile {
			current = LegacyDefaults.config()
			writeNow()
		} catch {
			// There, but unreadable (permissions): use the defaults, and never save over it.
			Logger.cycle.error("reading \(self.url.path) failed: \(error)")
			current = CycleConfig()
			isProtected = true
		}
	}

	/// Changes the config and saves it shortly (a slider being dragged writes once).
	package func update(_ change: (inout CycleConfig) -> Void) {
		let changed: Bool = lock.withLock {
			var next = current
			change(&next)
			guard next != current else { return false }
			current = next
			isUnsaved = true
			precondition(current == next, "the change is kept")
			return true
		}
		guard changed else { return }
		DispatchQueue.main.async { [self] in scheduleSave() }
	}

	/// Starts watching the file for edits made outside Cycle. Call once, on main.
	package func watch() {
		precondition(Thread.isMainThread, "file events are handled on main")
		guard directorySource == nil else { return }
		directorySource = source(for: directory) { [weak self] in self?.reload() }
		watchFile()
		precondition(
			fileSource == nil || directorySource != nil, "the file is watched within its folder")
	}

	/// Saves now whatever hasn't been saved yet (Cycle is quitting, or the file is about to
	/// be opened).
	@MainActor
	package func savePending() {
		saveWork?.cancel()
		saveWork = nil
		if lock.withLock({ isUnsaved }) { writeNow() }
		precondition(saveWork == nil, "nothing waits to be saved")
	}

	// MARK: Saving

	/// A save waits this long, so a burst of changes writes once.
	package static let saveDelay: TimeInterval = 0.3

	private func scheduleSave() {
		saveWork?.cancel()
		precondition(Thread.isMainThread, "saves are scheduled on main")
		let work = DispatchWorkItem { [weak self] in self?.writeNow() }
		saveWork = work
		precondition(!work.isCancelled, "the new save is pending")
		// Settings change in bursts while a slider moves; one write covers the burst.
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.saveDelay, execute: work)
	}

	private func writeNow() {
		saveWork = nil
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
		let data: Data
		do {
			data = try encoder.encode(config)
		} catch {
			preconditionFailure("a config always encodes: \(error)")
		}
		precondition(!data.isEmpty, "a config encodes to a JSON object")
		// Gone since: there's nothing left to protect.
		if isProtected, !FileManager.default.fileExists(atPath: url.path) { isProtected = false }
		guard !isProtected else { return saveFailed("the file there can't be read") }
		// Set first, so the file event this write causes isn't taken for an edit.
		let before = lock.withLock {
			let before = lastData
			lastData = data
			return before
		}
		do {
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			try data.write(to: url, options: .atomic)
		} catch {
			lock.withLock { lastData = before }
			return saveFailed(String(describing: error))
		}
		isFailing = false
		lock.withLock { isUnsaved = false }
		// An atomic write replaces the file, so the old one's watcher is stale.
		watchFile()
		precondition(saveWork == nil, "nothing waits once written")
	}

	/// The settings stay in memory, and the next change tries again. The delegate hears of
	/// the first failure in a row.
	private func saveFailed(_ reason: String) {
		precondition(!reason.isEmpty, "the log says why")
		Logger.cycle.error("saving \(self.url.path) failed: \(reason)")
		lock.withLock { isUnsaved = true }
		guard !isFailing else { return }
		isFailing = true
		// The first save can fail in `init`, before there's a delegate: see `isFailing`.
		guard delegate != nil else { return }
		MainActor.assumeIsolated { delegate?.configNotSaved() }
	}

	// MARK: Watching

	private func watchFile() {
		guard directorySource != nil else { return }
		fileSource?.cancel()
		fileSource = source(for: url) { [weak self] in self?.reload() }
	}

	private func reload() {
		precondition(Thread.isMainThread, "file events arrive on main")
		// The file can vanish mid-save (an atomic write renames over it); the next event reads it.
		let data: Data
		do {
			data = try Data(contentsOf: url)
		} catch {
			Logger.cycle.debug("\(self.url.path) not readable yet: \(error)")
			return
		}
		let isNew: Bool = lock.withLock {
			guard data != lastData else { return false }
			lastData = data
			return true
		}
		watchFile()
		guard isNew else { return }
		let found = Self.read(data, from: url)
		isProtected = !found.isCopied
		guard let config = found.config else { return }
		let changed: Bool = lock.withLock {
			guard config != current else { return false }
			current = config
			isUnsaved = false
			return true
		}
		precondition(!changed || self.config == config, "the edit is now the config")
		if changed { MainActor.assumeIsolated { delegate?.configChangedOutside() } }
	}

	private func source(for url: URL, onChange: @escaping () -> Void)
		-> DispatchSourceFileSystemObject?
	{
		precondition(url.isFileURL, "only files on disk can be watched")
		// Event-only: watching the file doesn't keep its volume from unmounting.
		let descriptor: FileDescriptor
		do {
			descriptor = try FileDescriptor.open(
				FilePath(url.path), .readOnly, options: [.eventOnly])
		} catch {
			// Usually not there yet; the folder's watch picks it up once it is.
			Logger.cycle.debug("watching \(url.path) failed: \(error)")
			return nil
		}
		let source = DispatchSource.makeFileSystemObjectSource(
			fileDescriptor: descriptor.rawValue, eventMask: [.write, .rename, .delete, .extend],
			queue: .main)
		source.setEventHandler(handler: onChange)
		source.setCancelHandler {
			do {
				try descriptor.close()
			} catch {
				Logger.cycle.error("closing the watch on \(url.path) failed: \(error)")
			}
		}
		source.resume()
		precondition(!source.isCancelled, "the watch is live")
		return source
	}

	/// The config in `data`, logging each value that fell back to its default; nil when it
	/// isn't JSON, so the current settings stay. Either way the next save drops what couldn't
	/// be read, so the file is first copied to `cycle.config.corrupt`; `isCopied` is false
	/// when that fails.
	private static func read(_ data: Data, from url: URL) -> (config: CycleConfig?, isCopied: Bool)
	{
		precondition(url.isFileURL, "the config is a file on disk")
		do {
			let (config, issues) = try CycleConfig.decode(data)
			for issue in issues {
				Logger.cycle.error("\(url.path): \(issue); using the default")
			}
			return (config, issues.isEmpty || keepCopy(of: data, from: url))
		} catch {
			Logger.cycle.error("\(url.path) isn't valid JSON (\(error)); keeping the settings")
			return (nil, keepCopy(of: data, from: url))
		}
	}

	/// Writes `data` beside the config as `cycle.config.corrupt`; returns whether it worked.
	private static func keepCopy(of data: Data, from url: URL) -> Bool {
		let aside = url.appendingPathExtension("corrupt")
		precondition(aside != url, "the copy goes beside the real file")
		do {
			try data.write(to: aside, options: .atomic)
			return true
		} catch {
			Logger.cycle.error("keeping a copy of the bad config failed: \(error)")
			return false
		}
	}
}
