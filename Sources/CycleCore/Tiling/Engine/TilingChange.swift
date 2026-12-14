import RiftCore

/// One tiling change, as undo keeps it: the display's remembered layout from before.
package struct TilingChange {
	package let display: String
	package let before: RiftLayout<RememberedSlot>?
	/// What changed, for the note undo shows ("Thirds", "Resize").
	package let label: String

	package init(display: String, before: RiftLayout<RememberedSlot>?, label: String) {
		self.display = display
		self.before = before
		self.label = label
	}
}
