import CoreGraphics
import CycleCore
import Darwin
import RiftCore
import Testing

/// Checks that the paths run on every drag step and every session leave nothing behind on
/// the heap. They do allocate (layouts are trees of values); what matters in an app that
/// runs for weeks is that all of it is given back.
@Suite(.serialized) struct NoGrowthTests {
	/// Each reading runs the path this often, so even a small leak per run adds up past the
	/// noise.
	static let runsPerReading = 200
	static let readingsMax = 10
	/// Bytes the runtime may hold on to between two readings.
	static let noiseBytesMax = 16 * 1024

	/// The least the heap grew over any reading of `path`. Other tests allocate at the same
	/// time, which can spoil one reading; a leak shows in all of them.
	private func growth(_ path: () -> Int) -> Int {
		var least = Int.max
		#expect(path() > 0)
		for _ in 0..<Self.readingsMax {
			let before = mstats().bytes_used
			for _ in 0..<Self.runsPerReading where path() == 0 { return .max }
			least = min(least, Int(mstats().bytes_used) - Int(before))
			if least <= Self.noiseBytesMax { break }
		}
		return least
	}

	@Test func droppingOnABoardLeavesNothingBehind() {
		let start = board(evenRow((1...8).map { CGWindowID($0) }))
		let preset = TilingPreset.builtin(.quarters)
		let grown = growth {
			start.dropping([20], on: .preset(preset, slot: 1))?.paneIDs.count ?? 0
		}
		#expect(grown <= Self.noiseBytesMax, "dropping grew the heap by \(grown) bytes")
	}

	@Test func layingOutTheSwitcherLeavesNothingBehind() {
		let windows = (1...40).map { window(CGWindowID($0), app: "App \($0 % 6)") }
		let widths = (1...200).map { CGFloat(40 + $0 % 90) }
		let grown = growth {
			let layout = SwitcherLayout.metrics(
				for: windows, style: .grouped, maxSize: CGSize(width: 1400, height: 800),
				showsSearchBar: false, showsPreviews: true)
			return Int(layout.fullSize.width)
				+ SwitcherLayout.flow(widths, spacing: 6, available: 1200).count
		}
		#expect(grown <= Self.noiseBytesMax, "laying out grew the heap by \(grown) bytes")
	}

	@Test func aLeakIsCaught() {
		var kept: [[UInt8]] = []
		let grown = growth {
			kept.append([UInt8](repeating: 1, count: 1024))
			return kept.count
		}
		#expect(grown > Self.noiseBytesMax)
	}
}
