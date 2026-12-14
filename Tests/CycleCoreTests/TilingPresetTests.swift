import CycleCore
import RiftCore
import Testing

/// Checks the presets' slot trees and orders: every built-in numbers its slots 0…n-1, both
/// orders visit every slot once, the main share is clamped, and names resolve. Runs each
/// built-in through the same checks.
@Suite struct TilingPresetTests {
	@Test(arguments: BuiltinPreset.allCases)
	func slotsAreNumberedInOrder(preset: BuiltinPreset) {
		let ids = preset.layout(mainShare: 0.6).paneIDs
		#expect(ids == Array(0..<ids.count))
	}

	@Test(arguments: BuiltinPreset.allCases)
	func ordersVisitEverySlotOnce(preset: BuiltinPreset) {
		let tiling = TilingPreset.builtin(preset)
		let count = tiling.layout(mainShare: 0.6).paneIDs.count
		#expect(tiling.readingOrder(mainShare: 0.6).sorted() == Array(0..<count))
		#expect(tiling.slotOrder(mainShare: 0.6).sorted() == Array(0..<count))
	}

	@Test func centrePutsTheMiddleSlotFirst() {
		#expect(TilingPreset.builtin(.centre).slotOrder(mainShare: 0.6) == [1, 0, 2])
		#expect(TilingPreset.builtin(.thirds).readingOrder(mainShare: 0.6) == [0, 1, 2])
	}

	@Test func quartersReadLeftToRightThenDown() {
		#expect(TilingPreset.builtin(.quarters).readingOrder(mainShare: 0.6) == [0, 1, 2, 3])
	}

	@Test(arguments: [(0.0, 0.3), (0.6, 0.6), (1.0, 0.8)])
	func mainShareIsClamped(asked: Double, used: Double) {
		let shares = widthShares(BuiltinPreset.mainStack.layout(mainShare: asked))
		#expect(shares[0] == used)
	}

	@Test func namesResolve() {
		#expect(TilingPreset.named("halves", customs: [])?.title == "Halves")
		#expect(TilingPreset.named("nope", customs: []) == nil)
		let custom = CustomPreset(id: "custom-1", name: "Mine", layout: evenRow([0, 1]))
		#expect(TilingPreset.named("custom-1", customs: [custom])?.isCustom == true)
		#expect(TilingPreset.all(customs: [custom]).count == BuiltinPreset.allCases.count + 1)
	}
}
