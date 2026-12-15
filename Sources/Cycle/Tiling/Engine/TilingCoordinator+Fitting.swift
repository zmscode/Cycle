import AppKit
import CycleCore
import RiftCore

/// Acts on how windows landed (worked out by `TilingFit`): windows a little too big for
/// their slot get room and are placed once more; the rest are shown with a warning outline
/// on the board. Layouts made later take the sizes learnt into account straight away.
extension TilingCoordinator {
	/// Checks the windows just placed on `board`. `retry` is false the second time, when
	/// nothing more is given room.
	func checkFit(
		_ outcome: PlacementOutcome, on board: TilingBoard, display: String,
		windows: [SwitcherWindow], retry: Bool
	) {
		let check = fit.check(
			outcome.frames, refused: outcome.refused, on: board, windows: windows, mayRetry: retry)
		unfit.subtract(check.fitting)
		unfit.formUnion(check.tooBig)
		precondition(unfit.isDisjoint(with: check.fitting), "a window that fits isn't outlined")
		if let layout = TilingFit.making(room: check.needs, on: board),
			let screen = NSScreen.screen(uuid: display)
		{
			store.save(layout, for: display, windows: windows)
			let refitted = TilingBoard.offscreen(
				on: screen, layout: store.layout(for: display), options: settings.tilingOptions)
			delegate?.layoutChanged(display, refitted.layout)
			place(refitted, windows: windows, animated: false, display: display, retry: false)
		} else {
			unfit.formUnion(check.needs.keys)
		}
		delegate?.unfitChanged(unfit)
	}
}
