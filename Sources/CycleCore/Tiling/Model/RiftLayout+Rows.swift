import RiftCore

/// Rows: a run of nested splits along one axis reads as one row of windows (Thirds is a
/// split of a split). Removing a window from a row shares its space among the others in
/// proportion, so an even row stays even, instead of Rift's default of handing it all to
/// the neighbour.
extension RiftLayout {
	/// The layout without `pane`, its row closing up proportionally; nil when it was the
	/// only pane. Unchanged when `pane` isn't in it.
	package func removingProportionally(_ pane: PaneID) -> RiftLayout? {
		guard contains(pane) else { return self }
		// Down: each split heads a row; note the rows passed through on the way to `pane`.
		var path: [(items: [(node: RiftLayout, share: Double)], index: Int, axis: RiftAxis)] = []
		var node = self
		while case .split(let split) = node {
			let items = Self.row(of: node, along: split.axis, share: 1)
			guard let index = items.firstIndex(where: { $0.node.contains(pane) }) else {
				preconditionFailure("a layout containing the pane has a row containing it")
			}
			path.append((items, index, split.axis))
			node = items[index].node
		}
		precondition(node == .pane(pane), "the walk ends at the pane")
		// Up: each row closes up around what's left of the item that held `pane`.
		var rest: RiftLayout?
		for level in path.reversed() {
			var items = level.items
			if let rest { items[level.index].node = rest } else { items.remove(at: level.index) }
			rest = Self.build(items, along: level.axis)
		}
		precondition(!(rest?.contains(pane) ?? false), "the pane is gone")
		return rest
	}

	/// The row `node` heads along `axis`: each item with its share of the row.
	private static func row(of node: RiftLayout, along axis: RiftAxis, share: Double)
		-> [(node: RiftLayout, share: Double)]
	{
		var items: [(node: RiftLayout, share: Double)] = []
		// First halves are popped before second halves, so items come out in order.
		var stack: [(node: RiftLayout, share: Double)] = [(node, share)]
		while let next = stack.popLast() {
			if case .split(let split) = next.node, split.axis == axis {
				stack.append((split.second, next.share * (1 - split.position)))
				stack.append((split.first, next.share * split.position))
			} else {
				items.append(next)
			}
		}
		precondition(!items.isEmpty, "a row has at least the node itself")
		precondition(abs(items.reduce(0) { $0 + $1.share } - share) < 1e-6, "the shares add up")
		return items
	}

	/// A row of items, nested like the presets build them, sharing the space in proportion
	/// to their shares.
	private static func build(_ items: [(node: RiftLayout, share: Double)], along axis: RiftAxis)
		-> RiftLayout?
	{
		guard let last = items.last else { return nil }
		// Folded from the end: each split gives its first item that item's part of the rest.
		var result = last.node
		var total = max(last.share, 0.0001)
		for item in items.dropLast().reversed() {
			let share = max(item.share, 0.0001)
			total += share
			result = .split(
				RiftSplit(axis: axis, position: share / total, first: item.node, second: result))
		}
		precondition(total > 0, "shares are kept above zero")
		precondition(result.paneIDs.count >= items.count, "every item is in the row")
		return result
	}
}
