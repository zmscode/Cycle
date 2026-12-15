import CoreGraphics
import CycleCore
import Testing

/// Checks where the tiling board goes: under the switcher, above it when there's no room,
/// else along the bottom of the screen, always within the visible area; and that the
/// preset chips sit in a row centered under the board.
@Suite struct BoardPlacementTests {
	let frame = CGRect(x: 0, y: 0, width: 1600, height: 1000)
	let visible = CGRect(x: 0, y: 0, width: 1600, height: 960)
	let presets: [TilingPreset] = [.builtin(.halves), .builtin(.thirds), .builtin(.quarters)]

	func placement(switcherY: CGFloat, height: CGFloat, x: CGFloat = 400) -> BoardPlacement {
		BoardPlacement.below(
			switcher: CGRect(x: x, y: switcherY, width: 800, height: height), frame: frame,
			visible: visible, presets: presets)
	}

	@Test func itGoesUnderTheSwitcher() {
		let card = placement(switcherY: 600, height: 200).card
		// The switcher's bottom edge is 400 from the top of the screen.
		#expect(card.minY == 400 + Theme.Tiling.boardOffset)
		#expect(card.midX == 800)
	}

	@Test func itGoesAboveWithNoRoomUnder() {
		let card = placement(switcherY: 50, height: 200).card
		#expect(card.maxY == 750 - Theme.Tiling.boardOffset)
	}

	@Test func itGoesAlongTheBottomWithNoRoomEitherWay() {
		let card = placement(switcherY: 100, height: 800).card
		#expect(card.maxY == 1000 - Theme.Tiling.boardOffset)
	}

	@Test(arguments: [-2000, 0, 1500] as [CGFloat])
	func itStaysOnTheScreen(x: CGFloat) {
		let card = placement(switcherY: 600, height: 200, x: x).card
		#expect(card.minX >= 0 && card.maxX <= 1600)
	}

	@Test func chipsSitInARowCenteredUnderTheBoard() throws {
		let placement = placement(switcherY: 600, height: 200)
		#expect(placement.chips.map(\.preset.id) == presets.map(\.id))
		let first = try #require(placement.chips.first?.rect)
		let last = try #require(placement.chips.last?.rect)
		#expect(abs((first.minX + last.maxX) / 2 - placement.screen.midX) < 0.01)
		#expect(first.minY == placement.screen.maxY + Theme.Tiling.chipsGap)
		#expect(last.maxY + Theme.Tiling.chipLabelHeight <= placement.card.maxY)
	}

	@Test(arguments: [20, 43, 64, 500])
	func everyChipShownHasASize(count: Int) throws {
		let many = (0..<count).map {
			TilingPreset(id: "custom-\($0)", title: "\($0)", shape: .custom(evenRow([0, 1])))
		}
		let placement = BoardPlacement.below(
			switcher: CGRect(x: 400, y: 600, width: 800, height: 200), frame: frame,
			visible: visible, presets: many)
		#expect(!placement.chips.isEmpty)
		#expect(placement.chips.allSatisfy { $0.rect.size.width >= Theme.Tiling.chipMinWidth })
		let last = try #require(placement.chips.last?.rect)
		#expect(last.maxX <= placement.screen.maxX + 0.01)
	}

	@Test func aWideMarginLeavesRoomForTiles() {
		let options = TilingOptions(margin: 200, gap: 0, mainShare: 0.5)
		let small = TilingBoard(
			layout: evenRow([CGWindowID(1), 2]),
			visible: CGRect(x: 0, y: 0, width: 300, height: 200),
			placement: BoardPlacement(card: .zero, screen: .zero, chips: []), displayScale: 1,
			options: options)
		#expect(small.tileArea.width > 0 && small.tileArea.height > 0)
		#expect(small.frames.values.allSatisfy { $0.width > 0 && $0.minX.isFinite })
	}

	@Test func noPresetsIsNoChips() {
		let placement = BoardPlacement.below(
			switcher: CGRect(x: 400, y: 600, width: 800, height: 200), frame: frame,
			visible: visible, presets: [])
		#expect(placement.chips.isEmpty)
		#expect(placement.card.contains(placement.screen))
	}
}
