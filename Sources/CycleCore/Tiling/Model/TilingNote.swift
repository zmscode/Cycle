/// The note at the foot of the switcher after a tiling change: what happened, and what
/// its Undo button would put back.
package struct TilingNote: Equatable {
	package let text: String
	/// The change Undo reverses ("Thirds"), or nil for no Undo button.
	package let undoLabel: String?
	/// Tells notes with the same text apart, so each restarts its timer.
	package let serial: Int

	package init(text: String, undoLabel: String?, serial: Int) {
		self.text = text
		self.undoLabel = undoLabel
		self.serial = serial
	}
}
