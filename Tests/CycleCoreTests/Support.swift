import ApplicationServices
import CoreGraphics
import CycleCore
import Foundation
import RiftCore

/// Shared builders for the tests: layouts, boards and windows without any real screen.

/// A small seeded generator (SplitMix64), so a model test that fails can be replayed from
/// the seed it prints. `SystemRandomNumberGenerator` can't be seeded.
struct SeededGenerator: RandomNumberGenerator {
	private var state: UInt64

	init(seed: UInt64) { state = seed }

	mutating func next() -> UInt64 {
		state &+= 0x9E37_79B9_7F4A_7C15
		var z = state
		z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE5_E9B9
		z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
		return z ^ (z >> 31)
	}
}

/// A 1600 × 1000 screen with no gaps, so frames are easy to reason about.
let screenRect = CGRect(x: 0, y: 0, width: 1600, height: 1000)

/// No dividers, no minimum size, and pixel rounding too fine to matter: frames are exactly
/// the shares. (At a real display scale, rounding adds up over a deep row.)
let exactMetrics = RiftMetrics(dividerThickness: 0, minimumPaneSize: .zero, displayScale: 1000)

func split<P>(_ axis: RiftAxis, _ position: Double, _ first: RiftLayout<P>, _ second: RiftLayout<P>)
	-> RiftLayout<P>
{
	.split(RiftSplit(axis: axis, position: position, first: first, second: second))
}

/// `ids` side by side, sharing the width evenly, nested the way Cycle's presets are.
func evenRow<P>(_ ids: [P], _ axis: RiftAxis = .horizontal) -> RiftLayout<P> {
	var result = RiftLayout<P>.pane(ids[ids.count - 1])
	for (index, id) in ids.dropLast().enumerated().reversed() {
		result = split(axis, 1 / Double(ids.count - index), .pane(id), result)
	}
	return result
}

func frames<P>(_ layout: RiftLayout<P>) -> [P: CGRect] {
	layout.geometry(in: screenRect, metrics: exactMetrics).paneFrames
}

/// Each pane's width as a share of the screen's, rounded to a thousandth.
func widthShares<P>(_ layout: RiftLayout<P>) -> [P: Double] {
	frames(layout).mapValues { ($0.width / screenRect.width * 1000).rounded() / 1000 }
}

let exactOptions = TilingOptions(margin: 0, gap: 0, mainShare: 0.6)

func board(_ layout: RiftLayout<CGWindowID>?, options: TilingOptions = exactOptions)
	-> TilingBoard
{
	TilingBoard(
		layout: layout, visible: screenRect,
		placement: BoardPlacement(card: .zero, screen: .zero, chips: []), displayScale: 1,
		options: options)
}

/// A tileable window: it has an Accessibility element (one that's never messaged).
func window(
	_ id: CGWindowID, app: String = "App", bundleID: String? = "com.example.app",
	title: String = "Doc", pid: pid_t = 100, size: CGSize = CGSize(width: 800, height: 600),
	windowless: Bool = false, readAt: TimeInterval = Date.timeIntervalSinceReferenceDate
) -> SwitcherWindow {
	SwitcherWindow(
		id: id, pid: pid, appName: app, bundleID: bundleID, title: title,
		bounds: CGRect(origin: .zero, size: size),
		axElement: windowless ? nil : AXUIElementCreateApplication(pid), isMinimized: false,
		isAppHidden: false, isOnOtherSpace: false, isWindowless: windowless,
		readAt: readAt)
}
