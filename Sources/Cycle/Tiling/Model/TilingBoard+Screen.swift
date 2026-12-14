import AppKit
import CycleCore
import RiftCore

extension TilingBoard {
	/// A board for `screen` that isn't drawn: for working out frames.
	static func offscreen(
		on screen: NSScreen, layout: RiftLayout<CGWindowID>?, options: TilingOptions
	) -> TilingBoard {
		let board = TilingBoard(
			layout: layout, visible: screen.visibleFrameTopLeft,
			placement: BoardPlacement(card: .zero, screen: .zero, chips: []),
			displayScale: screen.backingScaleFactor, options: options)
		precondition(board.rect.isEmpty, "an offscreen board isn't drawn")
		precondition(board.visible.size == screen.visibleFrame.size, "it pictures the screen")
		return board
	}
}
