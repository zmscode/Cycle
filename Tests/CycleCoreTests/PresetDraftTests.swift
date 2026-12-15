import CycleCore
import RiftCore
import Testing

/// Checks the preset editor's draft: splitting stops at the limit, presets that start past
/// it can still be changed, and saving numbers the slots afresh.
@Suite struct PresetDraftTests {
	func draft(_ slots: Int) -> PresetDraft {
		PresetDraft(startingWith: evenRow(Array(0..<slots)), name: "Mine")
	}

	@Test func splittingStopsAtTheLimit() {
		var draft = draft(1)
		for _ in 0..<PresetDraft.maximumSlots * 2 {
			draft.split(draft.layout.paneIDs[0], along: .horizontal)
		}
		#expect(draft.slotCount == PresetDraft.maximumSlots)
		#expect(!draft.canSplit)
	}

	@Test(arguments: [9, 40])
	func aPresetPastTheLimitCanBeChanged(slots: Int) {
		var draft = PresetDraft(
			editing: CustomPreset(id: "custom-a", name: "A", layout: evenRow(Array(0..<slots))))
		draft.split(0, along: .vertical)
		#expect(draft.slotCount == slots)
		draft.remove(0)
		#expect(draft.slotCount == slots - 1)
		#expect(draft.saved.layout.paneIDs == Array(0..<slots - 1))
	}

	@Test func theLastSlotStays() {
		var draft = draft(1)
		draft.remove(0)
		#expect(draft.slotCount == 1)
	}

	@Test func savingNumbersTheSlotsInReadingOrder() throws {
		var draft = draft(2)
		draft.split(0, along: .vertical)
		#expect(draft.layout.paneIDs == [0, 2, 1])
		#expect(draft.saved.layout.paneIDs == [0, 2, 1])
		draft.remove(0)
		#expect(draft.saved.layout.paneIDs == [0, 1])
	}

	@Test(arguments: [("", "Custom"), (" \n ", "Custom"), (" Two\nLines ", "Two Lines")])
	func aSavedNameIsOneLine(typed: String, saved: String) {
		var draft = draft(2)
		draft.name = typed
		#expect(draft.saved.name == saved)
	}

	@Test func dividersStayInRange() throws {
		var draft = draft(2)
		let id = try #require(draft.layout.splitIDs.first)
		draft.setPosition(5, ofSplit: id)
		#expect(widthShares(draft.layout)[0] == PresetDraft.positionRange.upperBound)
	}

	@Test func anAdjustedBuiltinKnowsWhatItReplaces() {
		let draft = PresetDraft(adjusting: .halves, mainShare: 0.6)
		#expect(draft.replacing == BuiltinPreset.halves.rawValue)
		#expect(draft.isNew && draft.id != BuiltinPreset.halves.rawValue)
	}
}
