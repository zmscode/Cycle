import CoreGraphics
import CycleCore
import os

/// The window server's list of windows.
enum WindowServer {
	/// The most entries read: many times what a busy Mac has, helper surfaces included.
	static let windowsMax = 4_096

	/// The windows matching `options`, front to back.
	static func windows(_ options: CGWindowListOption) -> [ServerWindow] {
		let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
		if list.count > windowsMax {
			Logger.cycle.error("\(list.count) windows listed; reading the first \(windowsMax)")
		}
		let windows = list.prefix(windowsMax).compactMap(ServerWindow.init(entry:))
		precondition(windows.count <= windowsMax, "the windows read are bounded")
		return windows
	}
}
