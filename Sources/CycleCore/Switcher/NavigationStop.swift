import CoreGraphics

/// Where a window sits for arrow-key movement: its index in the session's list and the
/// horizontal centre of its card within its row.
package struct NavigationStop: Equatable {
	package let index: Int
	package let x: CGFloat

	package init(index: Int, x: CGFloat) {
		self.index = index
		self.x = x
	}
}
