import AppKit
import ApplicationServices
import CycleCore
import Synchronization

/// AX side of enumeration.
enum AXWindows {
	struct Entry {
		let id: CGWindowID
		let element: AXUIElement
		let title: String?
		let frame: CGRect
		let isMinimized: Bool
		/// A dialog or panel rather than a document window.
		let isDialog: Bool
	}

	static func collect(pids: [pid_t]) -> [pid_t: [Entry]] {
		// The results are keyed by pid; a repeated pid would trap in `uniqueKeysWithValues`.
		precondition(Set(pids).count == pids.count, "each app is asked once")
		// Each app is asked on its own thread; each answer goes in its own slot.
		let collected = Mutex([[Entry]](repeating: [], count: pids.count))
		DispatchQueue.concurrentPerform(iterations: pids.count) { i in
			let found = windows(of: pids[i])
			collected.withLock { $0[i] = found }
		}
		let results = collected.withLock { $0 }
		precondition(results.count == pids.count, "one result per app")
		return Dictionary(uniqueKeysWithValues: zip(pids, results))
	}

	static func windows(of pid: pid_t) -> [Entry] {
		precondition(pid > 0, "only a running app has windows")
		let app = AXUIElementCreateApplication(pid)
		app.setTimeout(0.15)
		guard let list: [AXUIElement] = app.attribute(kAXWindowsAttribute) else { return [] }
		let entries: [Entry] = list.compactMap { element in
			var wid: CGWindowID = 0
			// P9 exception: this call MAY take a pointer, because only this SPI gives an
			// element's window ID. The ID MUST be used only after `.success`, and only when it
			// isn't 0.
			guard unsafe _AXUIElementGetWindow(element, &wid) == .success, wid != 0 else {
				return nil
			}
			let subrole: String? = element.attribute(kAXSubroleAttribute)
			guard subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole else {
				return nil
			}
			let position: CGPoint = element.pointAttribute(kAXPositionAttribute) ?? .zero
			let size: CGSize = element.sizeAttribute(kAXSizeAttribute) ?? .zero
			return Entry(
				id: wid, element: element,
				title: element.attribute(kAXTitleAttribute),
				frame: CGRect(origin: position, size: size),
				isMinimized: element.attribute(kAXMinimizedAttribute) ?? false,
				isDialog: subrole == kAXDialogSubrole
			)
		}
		precondition(
			entries.allSatisfy { $0.id != kCGNullWindowID }, "every entry is a real window")
		return entries
	}
}
