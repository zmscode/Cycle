import ApplicationServices
import CoreGraphics
import Foundation

/// One window the switcher can show. Mirrors the parts of DockDoor's `CapturedWindow` /
/// `WindowPreview` the switcher uses.
package struct SwitcherWindow: Identifiable, Sendable {
	package let id: CGWindowID
	package let pid: pid_t
	package let appName: String
	package let bundleID: String?
	package let title: String
	package let bounds: CGRect
	package let axElement: AXUIElement?
	package let isMinimized: Bool
	package let isAppHidden: Bool
	/// True when it lives on a Space other than the visible one(s).
	package let isOnOtherSpace: Bool
	/// Running apps with no windows get a placeholder entry (DockDoor's
	/// `windowSwitcherShowWindowlessApps`); its id is synthetic.
	package let isWindowless: Bool
	/// A dialog or panel (an Open panel, an alert) rather than a document window.
	package var isDialog: Bool
	/// When reading it began: `bounds` can be out of date for anything that moved it later.
	package let readAt: TimeInterval

	/// Whether the window can be tiled at all.
	package var canTile: Bool {
		!isWindowless && axElement != nil && !isOnOtherSpace
	}

	package var displayTitle: String {
		if isWindowless { return appName }
		return title.isEmpty ? appName : title
	}

	package init(
		id: CGWindowID, pid: pid_t, appName: String, bundleID: String?, title: String,
		bounds: CGRect, axElement: AXUIElement?, isMinimized: Bool, isAppHidden: Bool,
		isOnOtherSpace: Bool, isWindowless: Bool, isDialog: Bool = false,
		readAt: TimeInterval = Date.timeIntervalSinceReferenceDate
	) {
		self.id = id
		self.pid = pid
		self.appName = appName
		self.bundleID = bundleID
		self.title = title
		self.bounds = bounds
		self.axElement = axElement
		self.isMinimized = isMinimized
		self.isAppHidden = isAppHidden
		self.isOnOtherSpace = isOnOtherSpace
		self.isWindowless = isWindowless
		self.isDialog = isDialog
		self.readAt = readAt
	}
}
