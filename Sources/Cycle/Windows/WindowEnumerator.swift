import AppKit
import ApplicationServices
import CycleCore

/// Builds the switcher's window list. DockDoor keeps a live repository (`WindowKit` /
/// `WindowTracker`) fed by AX observers; this takes a snapshot when a session starts:
///
/// 1. CGWindowList (all windows, front to back) for ids, bounds, titles and z-order.
/// 2. Each regular app's AXWindows, keyed by `_AXUIElementGetWindow`, for minimized state,
///    subrole filtering and the AX element used to raise / close.
/// 3. `CGSCopySpacesForWindows` to tell windows on other Spaces apart.
enum WindowEnumerator {
	/// Unsorted windows plus their window-server z-order, safe to build off the main thread.
	struct Snapshot: Sendable {
		let windows: [SwitcherWindow]
		let zOrder: [CGWindowID: Int]
		/// When reading began: a window used later may be missing from it.
		let readAt: TimeInterval

		/// The same reading, without the cards for apps that have no windows.
		var withoutWindowless: Snapshot {
			Snapshot(windows: windows.filter { !$0.isWindowless }, zOrder: zOrder, readAt: readAt)
		}
	}

	/// The most windows with a title or an Accessibility element a session lists: far more
	/// than a switcher can show. Any past it are left out.
	static let windowsMax = 512

	/// Sorted most recent first. Main thread only: the MRU order lives there.
	@MainActor
	static func snapshot(order: MRUTracker, includeWindowless: Bool) -> [SwitcherWindow] {
		let snapshot = collect(includeWindowless: includeWindowless)
		let sorted = order.sort(snapshot)
		precondition(sorted.count == snapshot.windows.count, "sorting keeps every window")
		precondition(
			sorted.first?.id == nil || !snapshot.windows.isEmpty, "sorting invents nothing")
		return sorted
	}

	/// Reads the window server and each app's AX windows. Takes tens of milliseconds, or
	/// up to the AX timeout when an app hangs, so sessions call it on a background queue.
	nonisolated static func collect(includeWindowless: Bool) -> Snapshot {
		let readAt = Date.timeIntervalSinceReferenceDate
		let ownPID = ProcessInfo.processInfo.processIdentifier
		// Each app's process is read once, here: an app that quits reports -1 from then on.
		let apps = NSWorkspace.shared.runningApplications.filter {
			$0.activationPolicy == .regular && !$0.isTerminated
		}.map { (pid: $0.processIdentifier, app: $0) }.filter { $0.pid > 0 && $0.pid != ownPID }
		let appsByPID = Dictionary(
			apps.map { ($0.pid, $0.app) }, uniquingKeysWith: { a, _ in a })
		// 1. Window-server view, front to back.
		let server = serverWindows(of: appsByPID)
		// 2. AX windows per app, concurrently with a short messaging timeout so one hung app
		// can't stall the switcher.
		let axResults = AXWindows.collect(pids: Array(appsByPID.keys))
		// 3. Which window ids sit on the currently visible Spaces.
		let visible = Set(
			WindowServer.windows([.optionOnScreenOnly, .excludeDesktopElements]).map(\.id))
		var windows = currentSpaceWindows(
			axResults, apps: appsByPID, server: server.entries, visible: visible,
			readAt: readAt)
		windows += otherSpaceWindows(
			apps: appsByPID, server: server.entries,
			skipping: Set(windows.map(\.id)).union(visible), readAt: readAt)
		if includeWindowless {
			let withWindows = Set(windows.map(\.pid))
			windows += appsByPID.filter { !withWindows.contains($0.key) }
				.map { windowless($0.value, pid: $0.key, readAt: readAt) }
		}
		precondition(Set(windows.map(\.id)).count == windows.count, "each window is listed once")
		precondition(windows.allSatisfy { $0.pid != ownPID }, "Cycle never lists itself")
		return Snapshot(windows: windows, zOrder: server.zOrder, readAt: readAt)
	}

	/// Normal-layer windows of `apps`, front to back: their z-order and window-server entries.
	private static func serverWindows(of apps: [pid_t: NSRunningApplication])
		-> (zOrder: [CGWindowID: Int], entries: [CGWindowID: ServerWindow])
	{
		var zOrder: [CGWindowID: Int] = [:]
		var entries: [CGWindowID: ServerWindow] = [:]
		let listed = WindowServer.windows([.optionAll, .excludeDesktopElements])
		for (index, window) in listed.enumerated()
		where window.layer == 0 && apps[window.pid] != nil {
			zOrder[window.id] = index
			entries[window.id] = window
		}
		precondition(zOrder.count == entries.count, "every entry has a place in the order")
		precondition(Set(zOrder.values).count == zOrder.count, "no two windows share a place")
		return (zOrder, entries)
	}

	/// The windows AX sees: every window on the current Space, minimized ones included.
	private static func currentSpaceWindows(
		_ axResults: [pid_t: [AXWindows.Entry]], apps: [pid_t: NSRunningApplication],
		server: [CGWindowID: ServerWindow], visible: Set<CGWindowID>, readAt: TimeInterval
	) -> [SwitcherWindow] {
		var windows: [SwitcherWindow] = []
		var seen = Set<CGWindowID>()
		for (pid, axWindows) in axResults {
			guard let app = apps[pid] else { continue }
			for ax in axWindows {
				guard windows.count < windowsMax, !seen.contains(ax.id) else { continue }
				let cg = server[ax.id]
				let bounds = cg?.bounds ?? ax.frame
				guard bounds.width >= 40, bounds.height >= 40 else { continue }
				seen.insert(ax.id)
				let isElsewhere = !ax.isMinimized && !app.isHidden && !visible.contains(ax.id)
				windows.append(
					SwitcherWindow(
						id: ax.id, pid: pid,
						appName: app.localizedName ?? "",
						bundleID: app.bundleIdentifier,
						title: ax.title ?? cg?.title ?? "",
						bounds: bounds,
						axElement: ax.element,
						isMinimized: ax.isMinimized,
						isAppHidden: app.isHidden,
						isOnOtherSpace: isElsewhere,
						isWindowless: false,
						isDialog: ax.isDialog,
						readAt: readAt
					))
			}
		}
		precondition(seen.count == windows.count, "each window is listed once")
		precondition(windows.allSatisfy { $0.axElement != nil }, "AX windows keep their element")
		return windows
	}

	/// Windows on other Spaces aren't in AXWindows (AX only sees the current Space). The
	/// window server still lists them; keep those that sit in a real user Space.
	private static func otherSpaceWindows(
		apps: [pid_t: NSRunningApplication], server: [CGWindowID: ServerWindow],
		skipping listed: Set<CGWindowID>, readAt: TimeInterval
	) -> [SwitcherWindow] {
		let candidates = server.keys.filter { !listed.contains($0) }
		let spaced = Self.windowsInSomeSpace(Array(candidates))
		var windows: [SwitcherWindow] = []
		for wid in candidates where spaced.contains(wid) {
			guard windows.count < windowsMax, let entry = server[wid],
				let app = apps[entry.pid],
				let bounds = entry.bounds, bounds.width >= 100, bounds.height >= 100,
				entry.alpha > 0
			else { continue }
			let title = entry.title ?? ""
			// Untitled off-space windows are mostly helper surfaces; titles need Screen
			// Recording.
			guard !title.isEmpty else { continue }
			windows.append(
				SwitcherWindow(
					id: wid, pid: entry.pid, appName: app.localizedName ?? "",
					bundleID: app.bundleIdentifier,
					title: title, bounds: bounds, axElement: nil, isMinimized: false,
					isAppHidden: app.isHidden, isOnOtherSpace: true, isWindowless: false,
					readAt: readAt
				))
		}
		precondition(windows.count <= candidates.count, "only candidates are kept")
		precondition(windows.allSatisfy { !listed.contains($0.id) }, "no window is listed twice")
		return windows
	}

	/// A card for an app with no windows, under an ID no real window uses.
	private static func windowless(
		_ app: NSRunningApplication, pid: pid_t, readAt: TimeInterval
	) -> SwitcherWindow {
		precondition(pid > 0, "a running app has a process")
		let id = CGWindowID(UInt32.max - UInt32(truncatingIfNeeded: pid))
		precondition(id != kCGNullWindowID, "the ID counts down from the top, away from 0")
		return SwitcherWindow(
			id: id, pid: pid, appName: app.localizedName ?? "",
			bundleID: app.bundleIdentifier,
			title: "", bounds: .zero, axElement: nil, isMinimized: false,
			isAppHidden: app.isHidden, isOnOtherSpace: false, isWindowless: true, readAt: readAt)
	}

	private static func windowsInSomeSpace(_ ids: [CGWindowID]) -> Set<CGWindowID> {
		var result = Set<CGWindowID>()
		let cid = cgsMainConnectionID()
		precondition(cid != 0, "Cycle has a window-server connection")
		for wid in ids {
			let list = [NSNumber(value: wid)] as CFArray
			guard
				// P9 exception: this call MAY return an unmanaged reference, because the SPI
				// isn't annotated for Swift. It MUST be taken retained, exactly once: a Copy
				// function hands over ownership.
				let spaces = unsafe cgsCopySpacesForWindows(cid, 0x7, list)?.takeRetainedValue()
					as? [NSNumber],
				!spaces.isEmpty
			else { continue }
			result.insert(wid)
		}
		precondition(result.count <= ids.count, "only the IDs asked about are kept")
		return result
	}
}
