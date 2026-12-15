import AppKit
import CycleCore
import RiftCore

/// Undo: each drop, preset and divider drag remembers the layout from before, and undo
/// puts the last one back (right-click outside the switcher).
extension TilingCoordinator {
	var canUndo: Bool { !history.isEmpty }

	/// What undo would put back ("Thirds", "Resize"), if anything.
	var undoLabel: String? { history.label }

	/// Remembers `display`'s layout before a change named `label`.
	func record(_ display: String, label: String) {
		history.record(
			TilingChange(display: display, before: store.tree(for: display), label: label))
	}

	/// Undoes the last change: its display's layout goes back, and the windows still open
	/// return to their places. Calls `done` with what was undone, or nil with nothing to undo.
	func undo(done: @escaping (String?) -> Void) {
		guard let change = history.removeLast() else { return done(nil) }
		loader.load(includeWindowless: false) { [weak self] snapshot in
			MainActor.assumeIsolated {
				guard let self else { return }
				let changed = self.store.restore(
					change.before, for: change.display, windows: snapshot.windows)
				self.keepTiledOnly()
				for display in changed {
					self.delegate?.layoutChanged(display, self.store.layout(for: display))
				}
				self.retile(changed, windows: snapshot.windows)
				done(change.label)
			}
		}
	}
}
