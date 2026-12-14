import CoreGraphics
import RiftCore

/// A ready-made arrangement, as a Rift tree of numbered slots: one of Cycle's own, or one
/// made in the preset editor. Dropping a window on a slot lays the screen out this way:
/// the window takes that slot, windows already tiled fill the others (most important slot
/// first), and any slot left over stays empty for a later drop.
package struct TilingPreset: Identifiable, Hashable {
	package enum Shape: Hashable {
		case builtin(BuiltinPreset)
		case custom(RiftLayout<Int>)
	}

	/// The name `cycle.config` lists it by: a built-in's name, or `custom-<uuid>`.
	package let id: String
	package let title: String
	package let shape: Shape

	package static func builtin(_ preset: BuiltinPreset) -> TilingPreset {
		TilingPreset(id: preset.rawValue, title: preset.title, shape: .builtin(preset))
	}

	package init(id: String, title: String, shape: Shape) {
		self.id = id
		self.title = title
		self.shape = shape
	}

	package init(_ custom: CustomPreset) {
		self.init(id: custom.id, title: custom.name, shape: .custom(custom.layout))
	}

	package var isCustom: Bool {
		if case .custom = shape { true } else { false }
	}

	/// Shown when settings has never been changed.
	package static let defaultEnabled = BuiltinPreset.defaultEnabled.map(builtin)

	/// Every preset: Cycle's own, then `customs`.
	package static func all(customs: [CustomPreset]) -> [TilingPreset] {
		BuiltinPreset.allCases.map(builtin) + customs.map(TilingPreset.init)
	}

	/// The preset named `id`, among Cycle's own and `customs`.
	package static func named(_ id: String, customs: [CustomPreset]) -> TilingPreset? {
		if let builtin = BuiltinPreset(rawValue: id) { return .builtin(builtin) }
		return customs.first { $0.id == id }.map(TilingPreset.init)
	}

	/// The slot tree. `mainShare` is the main window's share of the width in Main + Stack
	/// and Centre.
	package func layout(mainShare: Double) -> RiftLayout<Int> {
		precondition((0...1).contains(mainShare), "the main window's share is a fraction")
		let layout: RiftLayout<Int> =
			switch shape {
			case .builtin(let preset): preset.layout(mainShare: mainShare)
			case .custom(let layout): layout
			}
		precondition(!layout.paneIDs.isEmpty, "a preset has at least one slot")
		return layout
	}

	/// Slots left to right, then top to bottom: the order marked windows fill them in.
	package func readingOrder(mainShare: Double) -> [Int] {
		let slots = layout(mainShare: mainShare)
		let order = slots.geometry(
			in: CGRect(x: 0, y: 0, width: 1600, height: 1000),
			metrics: RiftMetrics(dividerThickness: 0, minimumPaneSize: .zero)
		).paneFrames.sorted { a, b in
			abs(a.value.minY - b.value.minY) > 1
				? a.value.minY < b.value.minY : a.value.minX < b.value.minX
		}.map(\.key)
		precondition(order.count == slots.paneIDs.count, "every slot has a place in the order")
		precondition(Set(order).count == order.count, "each slot comes once")
		return order
	}

	/// Slots in the order windows fill them: the main one first. A custom preset's go
	/// largest first, then top to bottom and left to right.
	package func slotOrder(mainShare: Double) -> [Int] {
		let order: [Int]
		switch shape {
		case .builtin(let preset):
			order = preset.slotOrder(mainShare: mainShare)
		case .custom(let layout):
			let frames = layout.geometry(
				in: CGRect(x: 0, y: 0, width: 1600, height: 1000),
				metrics: RiftMetrics(dividerThickness: 0, minimumPaneSize: .zero)
			).paneFrames
			order = frames.sorted { a, b in
				let areaA = (a.value.width * a.value.height).rounded()
				let areaB = (b.value.width * b.value.height).rounded()
				if areaA != areaB { return areaA > areaB }
				if a.value.minY != b.value.minY { return a.value.minY < b.value.minY }
				return a.value.minX < b.value.minX
			}.map(\.key)
		}
		precondition(
			order.count == layout(mainShare: mainShare).paneIDs.count, "every slot is filled")
		precondition(Set(order).count == order.count, "each slot comes once")
		return order
	}
}
