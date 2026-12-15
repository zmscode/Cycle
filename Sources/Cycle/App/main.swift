import AppKit
import CycleCore

// Before anything talks to another app.
AXUIElement.limitAllWaits()

// `Cycle --dump` prints what a session would show, then exits (no tap, no panel).
if CommandLine.arguments.contains("--dump") {
	MainActor.assumeIsolated { Diagnostics.dump() }
	exit(0)
}

// `--workspace <name>` and `--settings` (from the `cycle` command): with Cycle already
// running they go to it and this copy exits; otherwise this copy starts up and does them
// once it's going (see AppDelegate).
RemoteRequest.forwardIfRunning(CommandLine.arguments)

#if DEBUG
	// `Cycle --render-board <folder>` renders the tiling board for scripted drags, then exits.
	if let index = CommandLine.arguments.firstIndex(of: "--render-board"),
		CommandLine.arguments.indices.contains(index + 1)
	{
		let folder = URL(fileURLWithPath: CommandLine.arguments[index + 1])
		do {
			try MainActor.assumeIsolated { try BoardRenderHarness.run(into: folder) }
		} catch {
			FileHandle.standardError.write(Data("render-board failed: \(error)\n".utf8))
			exit(1)
		}
		exit(0)
	}
#endif

MainActor.assumeIsolated {
	let app = NSApplication.shared
	let delegate = AppDelegate()
	app.delegate = delegate
	app.setActivationPolicy(.accessory)
	withExtendedLifetime(delegate) { app.run() }
}

@MainActor
enum Diagnostics {
	static func dump() {
		// Its own store: a dump reads `cycle.config` but runs no app.
		let settings = Settings(store: ConfigStore(directory: ConfigStore.defaultDirectory))
		let trusted = AXIsProcessTrusted()
		let capture = CGPreflightScreenCaptureAccess()
		print("accessibility trusted: \(trusted)  screen capture: \(capture)")
		let mru = MRUTracker()
		mru.start()
		let start = ContinuousClock.now
		let windows = WindowEnumerator.snapshot(
			order: mru, includeWindowless: settings.showWindowlessApps)
		print("snapshot: \(windows.count) windows in \(milliseconds(since: start)) ms")
		for w in windows {
			var flags: [String] = []
			if w.isMinimized { flags.append("min") }
			if w.isAppHidden { flags.append("hidden") }
			if w.isOnOtherSpace { flags.append("other-space") }
			if w.isWindowless { flags.append("windowless") }
			if w.axElement != nil { flags.append("ax") }
			let size = "\(Int(w.bounds.width))x\(Int(w.bounds.height))"
			let title = w.displayTitle.prefix(50)
			print("  \(w.id)\t\(w.appName) — \(title)\t\(size)\t[\(flags.joined(separator: ","))]")
			if !w.isWindowless {
				print("      capture: \(ThumbnailCache.inspect(w.id, settings: settings))")
			}
		}
		let cache = ThumbnailCache(settings: settings)
		let ids = windows.filter { !$0.isWindowless }.map(\.id)
		precondition(!ids.contains(kCGNullWindowID), "every window with a picture has an ID")
		var captured = 0
		let captureStart = ContinuousClock.now
		cache.capture(ids, best: false, maxAge: 0) { _, _ in captured += 1 }
		// The tracker's observers are on this run loop and point at it, unretained.
		withExtendedLifetime(mru) {
			while captured < ids.count, captureStart.duration(to: .now) < .seconds(3) {
				RunLoop.main.run(until: Date().addingTimeInterval(0.02))
			}
		}
		precondition(captured <= ids.count, "each window is captured at most once")
		print(
			"captured \(captured)/\(ids.count) thumbnails in"
				+ " \(milliseconds(since: captureStart)) ms")
	}
}

/// Whole milliseconds since `start`, for the timing lines `--dump` prints.
private func milliseconds(since start: ContinuousClock.Instant) -> Int {
	let elapsed = start.duration(to: .now)
	precondition(elapsed >= .zero, "this clock never goes back")
	return Int((elapsed / .milliseconds(1)).rounded())
}
