import CoreGraphics
import RiftCore

/// The layout a drop produces.
extension TilingBoard {
	/// The layout after dropping `ids` (the window picked up first) on `target`; nil when
	/// nothing changes. Several windows go side by side, or stacked along a screen edge or
	/// a split's edge, sharing the space evenly.
	package func dropping(_ ids: [CGWindowID], on target: TileTarget, slotOffset: Int = 0)
		-> RiftLayout<CGWindowID>?
	{
		guard let first = ids.first else { return nil }
		precondition(Set(ids).count == ids.count, "each window is picked up once")
		if case .preset(let preset, let slot) = target {
			return applying(preset, putting: ids, from: slot, offset: slotOffset)
		}
		if ids.count == 1 { return dropping(first, on: target) }

		let dragged = Set(ids)
		var rest = layout
		for id in ids where rest?.contains(id) == true {
			rest = rest?.removing(.pane(id))?.remaining
		}
		precondition(
			ids.allSatisfy { rest?.contains($0) != true }, "the dragged windows are lifted out")
		switch target {
		case .fill, .preset:
			return Self.row(ids, along: .horizontal)
		case .edge(let edge):
			let group = Self.row(ids, along: edge.axis.cross)
			return rest?.wrapping(group, edge: edge) ?? Self.row(ids, along: .horizontal)
		case .pane(let pane, let zone):
			guard !dragged.contains(pane), let rest else { return nil }
			guard let edge = zone.edge else {
				return rest.replacing(.pane(pane)) { _ in Self.row(ids, along: .horizontal) }
			}
			return rest.inserting(
				Self.row(ids, along: edge.axis.cross), at: .pane(pane), edge: edge)
		}
	}

	private func dropping(_ id: CGWindowID, on target: TileTarget) -> RiftLayout<CGWindowID>? {
		precondition(id != kCGNullWindowID, "a dragged window has an ID")
		precondition(!TilingSlot.isPlaceholder(id), "an empty slot is never dragged")
		guard let layout, layout.paneIDs != [id] else { return .pane(id) }
		switch target {
		case .fill, .preset:
			return .pane(id)
		case .edge(let edge):
			guard let rest = layout.contains(id) ? layout.removing(.pane(id))?.remaining : layout
			else { return .pane(id) }
			return rest.wrapping(.pane(id), edge: edge)
		case .pane(let pane, let zone):
			guard pane != id else { return nil }
			if layout.contains(id) {
				// Rift's own pane move: beside the target, or swapped with it.
				return layout.moving(id, to: pane, zone: zone)
			}
			guard let edge = zone.edge else {
				// Dropped in the middle: it takes that window's (or empty slot's) place.
				return layout.replacing(.pane(pane)) { _ in .pane(id) }
			}
			return layout.splitting(pane, with: id, edge: edge)
		}
	}

	/// `preset` with `ids` in it, then the windows already tiled (main slot first), then
	/// placeholders in any slots left over. Windows that don't fit stay where they are,
	/// untiled.
	private func applying(
		_ preset: TilingPreset, putting ids: [CGWindowID], from slot: Int, offset: Int
	) -> RiftLayout<CGWindowID> {
		let dragged = Set(ids)
		let tiled = (layout?.paneIDs ?? []).filter {
			!dragged.contains($0) && !TilingSlot.isPlaceholder($0)
		}
		var assigned = assignment(of: preset, putting: ids, from: slot, offset: offset)
		var waiting = tiled
		for other in preset.slotOrder(mainShare: mainShare) where assigned[other] == nil {
			guard !waiting.isEmpty else { break }
			assigned[other] = waiting.removeFirst()
		}
		precondition(Set(assigned.values).count == assigned.count, "a window takes one slot")
		let result = preset.layout(mainShare: mainShare).mapPanes {
			assigned[$0] ?? TilingSlot.placeholder($0)
		}
		let held = result.paneIDs.filter(TilingSlot.isPlaceholder).count
		precondition(result.paneIDs.count == assigned.count + held, "every slot is filled or held")
		return result
	}

	/// Which slot of `preset` each of `ids` takes. One window goes in `slot`, the one under
	/// the pointer. Several (marked) windows go in reading order, left to right and top to
	/// bottom, so window 1 takes the first slot, window 2 the next, and so on; `offset`
	/// (from scrolling) rotates them around the slots, and through which windows are left
	/// out when there are more windows than slots.
	package func assignment(
		of preset: TilingPreset, putting ids: [CGWindowID], from slot: Int, offset: Int
	) -> [Int: CGWindowID] {
		guard ids.count > 1 else { return ids.first.map { [slot: $0] } ?? [:] }
		let order = preset.readingOrder(mainShare: mainShare)
		let length = max(order.count, ids.count)
		let padded: [CGWindowID?] = ids + Array(repeating: nil, count: length - ids.count)
		let shift = ((offset % length) + length) % length
		let rotated = Array(padded[(length - shift)...] + padded[..<(length - shift)])
		var assigned: [Int: CGWindowID] = [:]
		for (slot, id) in zip(order, rotated) {
			if let id { assigned[slot] = id }
		}
		precondition(assigned.count <= order.count, "at most one window per slot")
		precondition(Set(assigned.values).count == assigned.count, "a window takes one slot")
		return assigned
	}

	/// `ids` side by side along `axis`, sharing it evenly.
	private static func row(_ ids: [CGWindowID], along axis: RiftAxis) -> RiftLayout<CGWindowID> {
		guard let last = ids.last else { preconditionFailure("an empty row") }
		// Folded from the end: the split at index i gives its pane 1 / (panes from i on).
		var result = RiftLayout<CGWindowID>.pane(last)
		for (index, id) in ids.dropLast().enumerated().reversed() {
			let remaining = ids.count - index
			result = .split(
				RiftSplit(
					axis: axis, position: 1 / Double(remaining), first: .pane(id), second: result))
		}
		precondition(result.paneIDs.count == ids.count, "every window is in the row")
		precondition(result.paneIDs.first == ids.first, "the row keeps the windows' order")
		return result
	}

	/// The current layout with `ids` in its empty slots (main slot first), when it's already
	/// laid out as `preset` and has room for all of them that aren't tiled yet; nil
	/// otherwise. Picking the preset that's already on screen adds to it rather than
	/// reshuffling it.
	package func filling(_ preset: TilingPreset, with ids: [CGWindowID]) -> RiftLayout<CGWindowID>?
	{
		guard let layout, Self.sameShape(layout, preset.layout(mainShare: mainShare)) else {
			return nil
		}
		let incoming = ids.filter { !layout.contains($0) }
		let order =
			incomingCount(ids, in: layout) > 1
			? preset.readingOrder(mainShare: mainShare) : preset.slotOrder(mainShare: mainShare)
		let empty = order.filter { layout.contains(TilingSlot.placeholder($0)) }
		guard !incoming.isEmpty, empty.count >= incoming.count else { return nil }
		precondition(Set(incoming).count == incoming.count, "each window is placed once")
		var result = layout
		for (slot, id) in zip(empty, incoming) {
			result =
				result.replacing(.pane(TilingSlot.placeholder(slot))) { _ in .pane(id) } ?? result
		}
		precondition(incoming.allSatisfy(result.contains), "every incoming window is placed")
		return result
	}

	private func incomingCount(_ ids: [CGWindowID], in layout: RiftLayout<CGWindowID>) -> Int {
		ids.filter { !layout.contains($0) }.count
	}

	/// Whether two layouts split the same way, whatever their panes.
	private static func sameShape<A, B>(_ a: RiftLayout<A>, _ b: RiftLayout<B>) -> Bool {
		var pairs: [(RiftLayout<A>, RiftLayout<B>)] = [(a, b)]
		var compared = 0
		while let pair = pairs.popLast() {
			compared += 1
			switch pair {
			case (.pane, .pane):
				continue
			case (.split(let x), .split(let y)):
				guard x.axis == y.axis, abs(x.position - y.position) < 0.01 else { return false }
				pairs.append((x.first, y.first))
				pairs.append((x.second, y.second))
			default:
				return false
			}
		}
		precondition(compared >= 1, "at least the roots are compared")
		precondition(a.paneIDs.count == b.paneIDs.count, "the same shape has the same panes")
		return true
	}
}
