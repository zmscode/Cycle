import CoreGraphics
import CycleCore
import RiftCore
import Testing

/// Checks `RiftLayout.removingProportionally`: removing a pane from a row shares its space
/// among the rest in proportion, at every depth, and leaves other rows alone. Fixed cases
/// cover the limits (absent pane, only pane, first, last); a seeded model test compares
/// random rows against a plain list of shares.
@Suite struct RiftLayoutRowsTests {
	@Test func removingAPaneThatIsNotThereChangesNothing() throws {
		let layout = evenRow([1, 2, 3])
		let result = try #require(layout.removingProportionally(9))
		#expect(result.paneIDs == [1, 2, 3])
		#expect(widthShares(result) == widthShares(layout))
	}

	@Test func removingTheOnlyPaneLeavesNothing() {
		#expect(RiftLayout.pane(1).removingProportionally(1) == nil)
	}

	@Test(arguments: [1, 2, 3])
	func removingFromThirdsLeavesEvenHalves(removed: Int) throws {
		let result = try #require(evenRow([1, 2, 3]).removingProportionally(removed))
		let left = [1, 2, 3].filter { $0 != removed }
		#expect(result.paneIDs == left)
		#expect(widthShares(result) == Dictionary(uniqueKeysWithValues: left.map { ($0, 0.5) }))
	}

	@Test func unevenRowKeepsItsProportions() throws {
		// 0.5 / 0.25 / 0.25: dropping the first leaves the other two even.
		let layout = split(.horizontal, 0.5, .pane(1), split(.horizontal, 0.5, .pane(2), .pane(3)))
		let result = try #require(layout.removingProportionally(1))
		#expect(widthShares(result) == [2: 0.5, 3: 0.5])
		// Dropping the last leaves 2 : 1.
		let shorter = try #require(layout.removingProportionally(3))
		#expect(widthShares(shorter) == [1: 0.667, 2: 0.333])
	}

	@Test func removingFromANestedRowLeavesTheOtherRowAlone() throws {
		// Quarters: two rows stacked; removing from the top row doesn't touch the bottom.
		let layout = split(.vertical, 0.5, evenRow([1, 2]), evenRow([3, 4]))
		let result = try #require(layout.removingProportionally(1))
		#expect(result.paneIDs == [2, 3, 4])
		let shares = widthShares(result)
		#expect(shares[2] == 1)
		#expect(shares[3] == 0.5)
		#expect(shares[4] == 0.5)
	}

	@Test func removingTheLastPaneOfANestedRowClosesTheRow() throws {
		let layout = split(.vertical, 0.5, .pane(1), evenRow([2, 3]))
		let result = try #require(layout.removingProportionally(1))
		#expect(result.paneIDs == [2, 3])
		#expect(frames(result)[2]?.height == screenRect.height)
	}

	/// Random rows of 1–12 panes with random weights; removing one must leave the others
	/// in order, with widths in the same proportions as before.
	@Test func randomRowsMatchAListOfShares() throws {
		let seed = UInt64.random(in: 0...UInt64.max)
		var rng = SeededGenerator(seed: seed)
		for _ in 0..<500 {
			let count = Int.random(in: 1...12, using: &rng)
			let ids = Array(0..<count)
			// Weights 1–10 keep every pane at 1% or more, as real rows are; the removal
			// floors shares at 0.0001 so a pane never collapses to nothing.
			let weights = ids.map { _ in Double.random(in: 1...10, using: &rng) }
			var layout = RiftLayout.pane(ids[count - 1])
			var rest = weights[count - 1]
			for id in ids.dropLast().reversed() {
				rest += weights[id]
				layout = split(.horizontal, weights[id] / rest, .pane(id), layout)
			}
			let before = frames(layout)
			let removed = Int.random(in: 0..<count, using: &rng)
			let result = layout.removingProportionally(removed)
			let kept = ids.filter { $0 != removed }
			guard let result else {
				#expect(kept.isEmpty, "seed \(seed)")
				continue
			}
			#expect(result.paneIDs == kept, "seed \(seed)")
			let total = kept.reduce(0.0) { $0 + (before[$1]?.width ?? 0) }
			let after = frames(result)
			for id in kept {
				let expected = (before[id]?.width ?? 0) / total * screenRect.width
				let actual = after[id]?.width ?? 0
				#expect(
					abs(actual - expected) < 1,
					"seed \(seed): pane \(id) of \(count), removed \(removed): \(actual) vs \(expected)"
				)
			}
		}
	}
}
