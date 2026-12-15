import CoreGraphics
import RiftCore

/// Windows that won't fit their slot: some apps have a minimum size, or round a resize up.
/// This compares where windows landed with where they were sent, remembers the smallest
/// size each app takes, and moves dividers to make room. A small overrun (up to
/// `Theme.Tiling.fitTolerance` of the slot) gets room; a larger one is left as it is.
package struct TilingFit {
	/// The most apps whose minimum sizes are kept.
	package static let minimumSizesMax = 256
	/// Overruns up to this many points are an app rounding its size, not a minimum.
	private static let slack: CGFloat = 6

	/// How windows landed in their slots.
	package struct Check {
		/// Windows that fit.
		package var fitting: Set<CGWindowID> = []
		/// Windows far too big for their slot, or that wouldn't move to it.
		package var tooBig: Set<CGWindowID> = []
		/// Windows a little too big, with the room each needs (a zero side is no need).
		package var needs: [CGWindowID: CGSize] = [:]
	}

	/// The smallest size each app's windows have been seen to take, by bundle ID; a zero
	/// side isn't known.
	package private(set) var minimumSizes: [String: CGSize] = [:]

	package init() {}

	/// `board`'s layout with room made for windows whose apps are known to need more than
	/// their slot gives; nil when nothing needs to change.
	package func fitted(_ board: TilingBoard, windows: [SwitcherWindow])
		-> RiftLayout<CGWindowID>?
	{
		guard !minimumSizes.isEmpty else { return nil }
		let byID = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
		let frames = board.frames
		var needs: [CGWindowID: CGSize] = [:]
		for id in frames.keys {
			guard let bundleID = byID[id]?.bundleID, let minimum = minimumSizes[bundleID]
			else { continue }
			needs[id] = minimum
		}
		precondition(needs.count <= frames.count, "only tiled windows need room")
		return Self.making(room: needs, on: board)
	}

	/// Compares where windows landed (`placed`) with their slots on `board`, remembering
	/// the size of each that overran. `refused` windows wouldn't move. With `mayRetry`
	/// false nothing is given room: every window that overran is too big.
	package mutating func check(
		_ placed: [CGWindowID: CGRect], refused: Set<CGWindowID>, on board: TilingBoard,
		windows: [SwitcherWindow], mayRetry: Bool
	) -> Check {
		let targets = board.frames
		let byID = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
		var check = Check()
		for (id, actual) in placed {
			guard let target = targets[id] else { continue }
			let over = CGSize(
				width: actual.width - target.width, height: actual.height - target.height)
			let overran = over.width > Self.slack || over.height > Self.slack
			let need = CGSize(
				width: over.width > Self.slack ? actual.width : 0,
				height: over.height > Self.slack ? actual.height : 0)
			// A window that wouldn't move says nothing about its app's smallest size.
			if refused.contains(id) {
				check.tooBig.insert(id)
				continue
			}
			guard overran else {
				check.fitting.insert(id)
				continue
			}
			if let bundleID = byID[id]?.bundleID { rememberMinimum(need, for: bundleID) }
			let tolerance = Theme.Tiling.fitTolerance
			if mayRetry, over.width <= target.width * tolerance,
				over.height <= target.height * tolerance
			{
				check.needs[id] = need
			} else {
				check.tooBig.insert(id)
			}
		}
		precondition(
			check.tooBig.isDisjoint(with: check.needs.keys),
			"a window is too big or given room, not both")
		precondition(check.fitting.isDisjoint(with: check.tooBig), "a window fits or it doesn't")
		return check
	}

	/// The layout with each window in `needs` given at least that size (a zero side is no
	/// need), by moving the nearest divider across each side that's too small; nil when
	/// nothing changes. A divider never goes past 10% from either end.
	package static func making(room needs: [CGWindowID: CGSize], on board: TilingBoard)
		-> RiftLayout<CGWindowID>?
	{
		guard var layout = board.layout, !needs.isEmpty else { return nil }
		precondition(board.tileArea.width > 0, "the board has room to share")
		let original = layout
		for (id, need) in needs.sorted(by: { $0.key < $1.key }) {
			for axis in [RiftAxis.horizontal, .vertical] {
				let geometry = layout.geometry(in: board.tileArea, metrics: board.metrics)
				guard let frame = geometry.paneFrames[id] else { continue }
				let have = axis == .horizontal ? frame.width : frame.height
				let wanted = axis == .horizontal ? need.width : need.height
				let short = wanted - have
				guard short > slack, have > 0,
					short <= have * Theme.Tiling.fitTolerance * 1.5,
					let step = layout.path(to: id)?.last(where: { $0.split.axis == axis }),
					let divider = geometry.dividers.first(where: { $0.splitID == step.split.id }),
					divider.available > 0
				else { continue }
				let side =
					step.inFirst ? divider.leadingLength : divider.available - divider.leadingLength
				// The window may share its side with others along the same axis: the side
				// grows by enough for the window's own share to cover the shortfall.
				let share = min(max(have / max(side, 1), 0.01), 1)
				let grown = (side + short / share) / divider.available
				let position = step.inFirst ? grown : 1 - grown
				layout =
					layout.settingPosition(min(max(position, 0.1), 0.9), ofSplit: step.split.id)
					?? layout
			}
		}
		precondition(layout.paneIDs == original.paneIDs, "making room moves no window")
		return layout == original ? nil : layout
	}

	private mutating func rememberMinimum(_ size: CGSize, for bundleID: String) {
		precondition(size.width >= 0 && size.height >= 0, "a minimum is never negative")
		// Full: one app's minimum goes to make room; it's learnt again if it matters.
		if minimumSizes[bundleID] == nil, minimumSizes.count >= Self.minimumSizesMax,
			let any = minimumSizes.keys.first
		{
			minimumSizes[any] = nil
		}
		let known = minimumSizes[bundleID] ?? .zero
		minimumSizes[bundleID] = CGSize(
			width: max(known.width, size.width), height: max(known.height, size.height))
		precondition(minimumSizes.count <= Self.minimumSizesMax, "the minimums are bounded")
	}
}
