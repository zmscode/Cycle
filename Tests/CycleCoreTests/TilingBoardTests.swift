import CoreGraphics
import CycleCore
import RiftCore
import Testing

/// Checks what a drop does to a board's layout: filling an empty screen, presets taking the
/// dragged windows first and the tiled ones next, rotation through the slots, windows
/// left out past a preset's slots, and filling a preset already on screen.
@Suite struct TilingBoardTests {
	@Test func oneWindowOnAnEmptyBoardFillsTheScreen() throws {
		let result = try #require(board(nil).dropping([1], on: .fill))
		#expect(result.paneIDs == [1])
	}

	@Test func droppingNothingChangesNothing() {
		#expect(board(nil).dropping([], on: .fill) == nil)
	}

	@Test func severalWindowsOnAnEmptyBoardShareItEvenly() throws {
		let result = try #require(board(nil).dropping([1, 2, 3], on: .fill))
		#expect(result.paneIDs == [1, 2, 3])
		#expect(Set(widthShares(result).values) == [0.333])
	}

	@Test func presetPutsTheDroppedWindowInTheHoveredSlot() throws {
		let tiled = evenRow([CGWindowID(10), 11])
		let preset = TilingPreset.builtin(.thirds)
		let result = try #require(board(tiled).dropping([1], on: .preset(preset, slot: 2)))
		#expect(result.paneIDs.last == 1)
		#expect(Set(result.paneIDs) == [1, 10, 11])
	}

	@Test func presetLeavesEmptySlotsForLaterDrops() throws {
		let preset = TilingPreset.builtin(.quarters)
		let result = try #require(board(nil).dropping([1], on: .preset(preset, slot: 0)))
		#expect(result.paneIDs.first == 1)
		#expect(result.paneIDs.dropFirst().allSatisfy(TilingSlot.isPlaceholder))
	}

	@Test func morewindowsThanSlotsLeavesTheRestOut() throws {
		let preset = TilingPreset.builtin(.halves)
		let result = try #require(board(nil).dropping([1, 2, 3], on: .preset(preset, slot: 0)))
		#expect(result.paneIDs == [1, 2])
	}

	@Test(arguments: [0, 1, 2, 3, -1])
	func scrollingRotatesWindowsThroughTheSlots(offset: Int) {
		let preset = TilingPreset.builtin(.thirds)
		let assigned = board(nil).assignment(
			of: preset, putting: [1, 2, 3], from: 0, offset: offset)
		let order = [0, 1, 2].map { assigned[$0] }
		let shift = ((offset % 3) + 3) % 3
		let ids: [CGWindowID] = [1, 2, 3]
		#expect(order == (0..<3).map { ids[($0 - shift + 3) % 3] })
	}

	@Test func fillingAPresetOnScreenUsesItsEmptySlots() throws {
		let preset = TilingPreset.builtin(.thirds)
		let onScreen = try #require(board(nil).dropping([1], on: .preset(preset, slot: 0)))
		let filled = try #require(board(onScreen).filling(preset, with: [2, 3]))
		#expect(filled.paneIDs == [1, 2, 3])
	}

	@Test func fillingADifferentShapeIsRefused() throws {
		let onScreen = evenRow([CGWindowID(1), 2])
		#expect(board(onScreen).filling(.builtin(.thirds), with: [3]) == nil)
	}

	@Test func marginShrinksTheTilingArea() {
		let options = TilingOptions(margin: 20, gap: 0, mainShare: 0.6)
		let tiles = board(.pane(1), options: options).frames
		#expect(tiles[1] == screenRect.insetBy(dx: 20, dy: 20))
	}

	@Test func optionsFromTheConfigAreClamped() {
		#expect(TilingOptions(margin: 1e300, gap: 1e300, mainShare: 0.5).margin == 200)
		let options = TilingOptions(margin: -5, gap: .infinity, mainShare: 2)
		#expect(options.margin == 0)
		#expect(options.gap == 0)
		#expect(options.mainShare == 0.8)
	}
}
