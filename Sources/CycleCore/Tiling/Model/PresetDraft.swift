import CoreGraphics
import Foundation
import RiftCore

/// A preset being made or changed in the editor. Slots keep their numbers while editing,
/// so they animate as the layout changes; saving numbers them afresh in reading order.
package struct PresetDraft: Equatable {
	/// How many slots the editor splits a preset into. One made by hand, or from a busy
	/// screen, can start with more: it can be changed, but not split further.
	package static let maximumSlots = 8
	/// How far a divider may go towards either side.
	package static let positionRange = 0.15...0.85

	package var id: String
	package var name: String
	package var layout: RiftLayout<Int>
	/// Not saved yet (no Delete).
	package let isNew: Bool
	/// The built-in preset this is an adjusted copy of: saving puts the copy in its place
	/// on the board, so it keeps the built-in's ⌘ number.
	package let replacing: String?

	/// A new preset, starting as `layout`.
	package init(startingWith layout: RiftLayout<Int>, name: String) {
		id = CustomPreset.newID()
		self.name = name
		self.layout = layout
		isNew = true
		replacing = nil
		precondition(slotCount >= 1, "a preset has at least one slot")
		precondition(!id.isEmpty, "a new preset has an ID")
	}

	/// A custom copy of a built-in preset, to change its proportions.
	package init(adjusting preset: BuiltinPreset, mainShare: Double) {
		id = CustomPreset.newID()
		name = "\(preset.title) Adjusted"
		layout = preset.layout(mainShare: mainShare)
		isNew = true
		replacing = preset.rawValue
		precondition(replacing != id, "the copy is a new preset")
		precondition(slotCount <= Self.maximumSlots, "a built-in fits the slot limit")
	}

	package init(editing preset: CustomPreset) {
		id = preset.id
		name = preset.name
		layout = preset.layout
		isNew = false
		replacing = nil
		precondition(!id.isEmpty, "a saved preset has an ID")
		precondition(slotCount >= 1, "a preset has at least one slot")
	}

	package var slotCount: Int { layout.paneIDs.count }
	package var canSplit: Bool { slotCount < Self.maximumSlots }
	package var canRemove: Bool { slotCount > 1 }

	/// Splits `slot` in two along `axis` (side by side for horizontal).
	package mutating func split(_ slot: Int, along axis: RiftAxis) {
		guard canSplit else { return }
		precondition(layout.paneIDs.contains(slot), "only a slot in the layout is split")
		let new = (layout.paneIDs.max() ?? 0) + 1
		layout =
			layout.splitting(slot, with: new, edge: axis == .horizontal ? .right : .bottom)
			?? layout
		precondition(slotCount <= Self.maximumSlots, "splitting stops at the slot limit")
	}

	package mutating func remove(_ slot: Int) {
		guard canRemove, let rest = layout.removingProportionally(slot) else { return }
		layout = rest
	}

	package mutating func setPosition(_ position: Double, ofSplit id: UUID) {
		let clamped = min(
			max(position, Self.positionRange.lowerBound), Self.positionRange.upperBound)
		layout = layout.settingPosition(clamped, ofSplit: id) ?? layout
	}

	/// Starts again from `layout` (a built-in, or the screen's own).
	package mutating func start(from layout: RiftLayout<Int>) {
		self.layout = layout
	}

	/// The preset to save: slots numbered from 0, top to bottom and left to right.
	package var saved: CustomPreset {
		let frames = layout.geometry(
			in: CGRect(x: 0, y: 0, width: 1600, height: 1000),
			metrics: RiftMetrics(dividerThickness: 0, minimumPaneSize: .zero)
		).paneFrames
		let order = frames.sorted { a, b in
			abs(a.value.minY - b.value.minY) > 1
				? a.value.minY < b.value.minY : a.value.minX < b.value.minX
		}.map(\.key)
		precondition(order.count == slotCount, "every slot has a frame")
		let number = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
		precondition(Set(number.values) == Set(0..<slotCount), "slots are numbered 0, 1, 2…")
		let trimmed = name.singleLine
		return CustomPreset(
			id: id, name: trimmed.isEmpty ? "Custom" : trimmed,
			layout: layout.mapPanes { number[$0] ?? $0 })
	}
}
