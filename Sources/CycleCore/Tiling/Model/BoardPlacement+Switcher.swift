import CoreGraphics

extension BoardPlacement {
	/// The board's placement for a screen with `frame` and `visible` area (AppKit
	/// coordinates) and the switcher at `switcher`, picturing a display whose visible area is
	/// `pictured` (the same screen, unless another display was picked mid-drag). Presets that
	/// don't fit in a row under the board are left off it.
	package static func below(
		switcher: CGRect, frame: CGRect, visible: CGRect, pictured: CGRect? = nil,
		presets: [TilingPreset]
	) -> BoardPlacement {
		let pictured = pictured ?? visible
		precondition(
			frame.contains(visible) || visible.isEmpty, "the visible area is on the screen")
		let aspect = pictured.height / max(pictured.width, 1)
		// Tall displays get a narrower card, so it fits under the switcher.
		let width = min(
			Theme.Tiling.boardWidth, visible.width * 0.4,
			Theme.Tiling.boardWidth * 0.75 / max(aspect, 0.01))
		let height = width * aspect
		let padding = Theme.Tiling.boardPadding
		let header = Theme.Tiling.boardHeaderHeight
		let presets = Array(presets.prefix(chipsMax(boardWidth: width)))
		let chip = chipSize(count: presets.count, boardWidth: width, aspect: aspect)
		let chipsHeight =
			presets.isEmpty ? 0 : Theme.Tiling.chipsGap + chip.height + Theme.Tiling.chipLabelHeight
		let cardSize = CGSize(
			width: width + padding * 2, height: header + height + chipsHeight + padding * 2)
		let card = CGRect(
			origin: cardOrigin(cardSize, switcher: switcher, frame: frame, visible: visible),
			size: cardSize)
		let board = CGRect(
			x: card.minX + padding, y: card.minY + padding + header, width: width, height: height)
		precondition(card.contains(board.insetBy(dx: 1, dy: 1)), "the board sits on its card")
		return BoardPlacement(
			card: card, screen: board, chips: chips(presets, size: chip, under: board))
	}

	/// The card's top-left corner: under the switcher, else above it, else along the bottom
	/// of the screen.
	private static func cardOrigin(
		_ size: CGSize, switcher: CGRect, frame: CGRect, visible: CGRect
	) -> CGPoint {
		precondition(size.width > 0 || visible.isEmpty, "the card has a size")
		let offset = Theme.Tiling.boardOffset
		// Overlay coordinates: top-left of the screen, y down.
		let top = frame.maxY - switcher.maxY
		let bottom = frame.maxY - switcher.minY
		let visibleTop = frame.maxY - visible.maxY
		let visibleBottom = frame.maxY - visible.minY
		let y: CGFloat
		if bottom + offset + size.height <= visibleBottom - offset {
			y = bottom + offset
		} else if top - offset - size.height >= visibleTop + offset {
			y = top - offset - size.height
		} else {
			y = visibleBottom - offset - size.height
		}
		let midX = switcher.midX - frame.minX
		let x = min(
			max(midX - size.width / 2, visible.minX - frame.minX + offset),
			visible.maxX - frame.minX - offset - size.width)
		return CGPoint(x: x, y: y)
	}

	/// How many preset chips fit in a row as wide as the board.
	private static func chipsMax(boardWidth: CGFloat) -> Int {
		let spacing = Theme.Tiling.chipSpacing
		let each = Theme.Tiling.chipMinWidth + spacing
		precondition(each > 0, "a chip takes some room")
		return max(Int((boardWidth + spacing) / each), 0)
	}

	/// How big each of `count` preset chips is, in a row as wide as the board.
	private static func chipSize(count: Int, boardWidth: CGFloat, aspect: CGFloat) -> CGSize {
		precondition(count >= 0, "a count is never negative")
		guard count > 0 else { return .zero }
		let spacing = Theme.Tiling.chipSpacing * CGFloat(count - 1)
		let width = min(Theme.Tiling.chipMaxWidth, (boardWidth - spacing) / CGFloat(count))
		precondition(width >= Theme.Tiling.chipMinWidth - 0.01, "only chips that fit are shown")
		return CGSize(width: width, height: width * aspect)
	}

	/// A row of small screens centered under the board, each with its name.
	private static func chips(_ presets: [TilingPreset], size: CGSize, under board: CGRect)
		-> [PresetChip]
	{
		let spacing = Theme.Tiling.chipSpacing
		let count = CGFloat(presets.count)
		let rowWidth = size.width * count + spacing * max(count - 1, 0)
		let left = board.midX - rowWidth / 2
		let y = board.maxY + Theme.Tiling.chipsGap
		let chips = presets.enumerated().map { index, preset in
			PresetChip(
				preset: preset,
				rect: CGRect(
					x: left + CGFloat(index) * (size.width + spacing), y: y, width: size.width,
					height: size.height))
		}
		precondition(chips.count == presets.count, "one chip per preset")
		return chips
	}
}
