import CoreGraphics
import CycleCore
import Foundation
import Testing

/// Checks window-server entries are read into typed windows, and that an entry missing an
/// ID, owner or layer, or with one of the wrong type, is refused.
@Suite struct ServerWindowTests {
	let entry: [String: Any] = [
		kCGWindowNumber as String: NSNumber(value: 42),
		kCGWindowOwnerPID as String: NSNumber(value: 100),
		kCGWindowLayer as String: NSNumber(value: 0),
		kCGWindowAlpha as String: NSNumber(value: 0.5),
		kCGWindowName as String: "Doc",
		kCGWindowBounds as String: ["X": 10, "Y": 20, "Width": 300, "Height": 200]
			as NSDictionary,
	]

	@Test func aWholeEntryIsRead() throws {
		let window = try #require(ServerWindow(entry: entry))
		#expect(window.id == 42)
		#expect(window.pid == 100)
		#expect(window.layer == 0)
		#expect(window.title == "Doc")
		#expect(window.alpha == 0.5)
		#expect(window.bounds == CGRect(x: 10, y: 20, width: 300, height: 200))
	}

	@Test(
		arguments: [kCGWindowNumber, kCGWindowOwnerPID, kCGWindowLayer] as [CFString] as [String])
	func anEntryWithoutItsBasicsIsRefused(key: String) {
		var missing = entry
		missing[key] = nil
		#expect(ServerWindow(entry: missing) == nil)
		var wrong = entry
		wrong[key] = "nope"
		#expect(ServerWindow(entry: wrong) == nil)
	}

	@Test func windowZeroIsNoWindow() {
		var zero = entry
		zero[kCGWindowNumber as String] = NSNumber(value: 0)
		#expect(ServerWindow(entry: zero) == nil)
	}

	@Test func titleBoundsAndAlphaAreOptional() throws {
		var bare = entry
		bare[kCGWindowName as String] = nil
		bare[kCGWindowBounds as String] = nil
		bare[kCGWindowAlpha as String] = nil
		let window = try #require(ServerWindow(entry: bare))
		#expect(window.title == nil)
		#expect(window.bounds == nil)
		#expect(window.alpha == 1)
	}
}
