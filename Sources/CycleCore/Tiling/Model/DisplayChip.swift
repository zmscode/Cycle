import CoreGraphics

/// One display in the board's header, while there's more than one: hovering it during a
/// drag switches the board to that display.
package struct DisplayChip: Identifiable {
	/// The display's UUID.
	package let display: String
	/// Its number, left to right as the displays are arranged.
	package let number: Int
	/// The chip, in the overlay's coordinates.
	package let rect: CGRect
	package var id: String { display }

	package init(display: String, number: Int, rect: CGRect) {
		self.display = display
		self.number = number
		self.rect = rect
	}
}
