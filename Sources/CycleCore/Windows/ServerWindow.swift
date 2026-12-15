import CoreGraphics
import Foundation

/// One window as the window server lists it, read out of its untyped dictionary once.
package struct ServerWindow: Sendable, Equatable {
	package let id: CGWindowID
	package let pid: pid_t
	/// 0 for normal windows; panels, menus and the Dock sit on others.
	package let layer: Int
	/// Needs Screen Recording; nil without it, or when the window has no title.
	package let title: String?
	package let bounds: CGRect?
	package let alpha: Double

	/// The window in `entry` (from `CGWindowListCopyWindowInfo`); nil without an ID, an
	/// owner or a layer, which every real entry has.
	package init?(entry: [String: Any]) {
		guard let id = entry[kCGWindowNumber as String] as? CGWindowID, id != kCGNullWindowID,
			let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
			let layer = entry[kCGWindowLayer as String] as? Int
		else { return nil }
		self.id = id
		self.pid = pid
		self.layer = layer
		title = entry[kCGWindowName as String] as? String
		bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap {
			CGRect(dictionaryRepresentation: $0 as CFDictionary)
		}
		alpha = entry[kCGWindowAlpha as String] as? Double ?? 1
	}
}
