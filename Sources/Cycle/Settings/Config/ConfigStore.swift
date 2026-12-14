import AppKit
import System
import os
import CycleCore

/// Hears about hand edits to `cycle.config`.
@MainActor
protocol ConfigStoreDelegate: AnyObject {
	/// The file changed outside Cycle, and the config now holds the edit.
	func configChangedOutside()
}

/// Reads and writes `cycle.config` (in `$XDG_CONFIG_HOME/cycle`, else `~/.config/cycle`).
/// Changes made in the app are written back shortly after; edits made to the file by hand
/// are picked up while Cycle runs. On first run the file is created from the settings
/// Cycle used to keep in UserDefaults.
///
/// P9 exception: `@unchecked Sendable`. The config and the bytes last seen are behind
/// `lock`, since previews read the config off the main thread; everything else (the save,
/// the file watches, the delegate) is touched only on main, which each use asserts.
final class ConfigStore: @unchecked Sendable {
	/// The folder holding `cycle.config` and Cycle's other files (remembered layouts).
	let directory: URL
	let url: URL
	/// Told on main after the file was changed by something other than Cycle.
	weak var delegate: (any ConfigStoreDelegate)?

	private let lock = NSLock()
	private var current: CycleConfig
	/// The bytes last read or written, so Cycle's own writes aren't taken for edits.
	private var lastData: Data?
	private var saveWork: DispatchWorkItem?
	private var directorySource: DispatchSourceFileSystemObject?
	private var fileSource: DispatchSourceFileSystemObject?

	var config: CycleConfig {
		lock.withLock { current }
	}

	/// `$XDG_CONFIG_HOME/cycle`, else `~/.config/cycle`.
	static var defaultDirectory: URL {
		let base =
			ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map {
				URL(fileURLWithPath: $0, isDirectory: true)
			}
			?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config")
		return base.appending(path: "cycle", directoryHint: .isDirectory)
	}

	/// The store for `cycle.config` in `directory`. The app makes one, at launch.
	init(directory: URL) {
		self.directory = directory
		url = directory.appending(path: "cycle.config")
		precondition(url.isFileURL, "the config is a file on disk")
		precondition(
			url.deletingLastPathComponent() == directory, "the config is in Cycle's folder")
		do {
			let data = try Data(contentsOf: url)
			current = Self.read(data, from: url) ?? CycleConfig()
			lastData = data
		} catch let error as CocoaError where error.code == .fileReadNoSuchFile {
			current = LegacyDefaults.config()
			writeNow()
		} catch {
			// There, but unreadable (permissions): use the defaults and leave the file alone.
			Logger.cycle.error("reading \(self.url.path) failed: \(error)")
			current = CycleConfig()
		}
	}

	/// Changes the config and saves it shortly (a slider being dragged writes once).
	func update(_ change: (inout CycleConfig) -> Void) {
		let changed: Bool = lock.withLock {
			var next = current
			change(&next)
			guard next != current else { return false }
			current = next
			precondition(current == next, "the change is kept")
			return true
		}
		guard changed else { return }
		DispatchQueue.main.async { [self] in scheduleSave() }
	}

	/// Starts watching the file for edits made outside Cycle. Call once, on main.
	func watch() {
		precondition(Thread.isMainThread, "file events are handled on main")
		guard directorySource == nil else { return }
		directorySource = source(for: directory) { [weak self] in self?.reload() }
		watchFile()
		precondition(
			fileSource == nil || directorySource != nil, "the file is watched within its folder")
	}

	/// Opens the file in the app registered for it, else TextEdit (".config" usually has
	/// no owner).
	@MainActor
	func openInEditor() {
		// Anything waiting to be saved goes in first.
		if let saveWork, !saveWork.isCancelled {
			saveWork.cancel()
			writeNow()
		}
		precondition(saveWork == nil || saveWork?.isCancelled == true, "nothing waits to be saved")
		precondition(url.isFileURL, "the editor opens a file on disk")
		let workspace = NSWorkspace.shared
		if workspace.urlForApplication(toOpen: url) != nil {
			workspace.open(url)
		} else if let editor = workspace.urlForApplication(
			withBundleIdentifier: "dev.zed.Zed")
		{
			workspace.open(
				[url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
		}
	}

	// MARK: Saving

	/// A save waits this long, so a burst of changes writes once.
	static let saveDelay: TimeInterval = 0.3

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
		lock.withLock { lastData = data }
		do {
			try FileManager.default.createDirectory(
				at: directory, withIntermediateDirectories: true)
			try data.write(to: url, options: .atomic)
		} catch {
			Logger.cycle.error("saving \(self.url.path) failed: \(error)")
		}
		// An atomic write replaces the file, so the old one's watcher is stale.
		watchFile()
		precondition(saveWork == nil, "nothing waits once written")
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
		guard let config = Self.read(data, from: url) else { return }
		let changed: Bool = lock.withLock {
			guard config != current else { return false }
			current = config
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

	/// The config in `data`, logging each value that fell back to its default. A file that
	/// isn't JSON is logged and copied to `cycle.config.corrupt`, since the next save
	/// replaces it, and nil is returned so the current settings stay.
	private static func read(_ data: Data, from url: URL) -> CycleConfig? {
		precondition(url.isFileURL, "the config is a file on disk")
		do {
			let (config, issues) = try CycleConfig.decode(data)
			for issue in issues {
				Logger.cycle.error("\(url.path): \(issue); using the default")
			}
			return config
		} catch {
			Logger.cycle.error("\(url.path) isn't valid JSON (\(error)); keeping the settings")
			let aside = url.appendingPathExtension("corrupt")
			do {
				if FileManager.default.fileExists(atPath: aside.path) {
					try FileManager.default.removeItem(at: aside)
				}
				try data.write(to: aside, options: .atomic)
			} catch {
				Logger.cycle.error("keeping a copy of the bad config failed: \(error)")
			}
			return nil
		}
	}
}
