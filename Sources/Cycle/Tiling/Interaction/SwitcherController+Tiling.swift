import AppKit
import CycleCore
import RiftCore

/// Drag-to-tile: hold a card (or press and move it) and the tiling board appears under the
/// switcher; drop the window on it to tile it. While a window is dragged the session stays
/// open even if the modifier is let go; dropping then switches to that window.
extension SwitcherController {
	/// Wires the drag tracker to this session. Called once.
	func setUpDragTracker() {
		precondition(dragTracker.delegate == nil, "the tracker is wired once")
		dragTracker.delegate = self
		precondition(dragTracker.delegate === self, "drags reach the controller")
	}

	/// Picks up `id`: a card from the switcher, or a tile from the board. A card can go between
	/// the press and the drag (it's filtered out, or its window closes); then nothing is.
	func beginDrag(_ id: CGWindowID, fromBoard: Bool) {
		guard isActive, state.drag == nil, let frame = panelFrame, let screen = panelScreen
		else { return }
		guard fromBoard || state.windows.contains(where: { $0.id == id }) else { return }
		let layout = tiling.layout(for: screen, windows: state.recentOrder)
		precondition(dragTracker.isDragging || fromBoard, "a card drag comes from the tracker")
		// The board may be showing already; the drag takes it over.
		let placement =
			state.board?.placement
			?? tilingOverlay.show(on: screen, below: frame, presets: settings.tilingPresets)
		boardDividers.hideAll()
		let board = TilingBoard(
			layout: layout, visible: screen.visibleFrameTopLeft, placement: placement,
			displayScale: screen.backingScaleFactor, options: settings.tilingOptions)
		if state.windows.contains(where: { $0.id == id }) { state.selectedID = id }
		// A marked card brings the other marked windows with it.
		let ids = !fromBoard && state.markedIDs.contains(id) ? draggableMarks() : [id]
		var drag = WindowDrag(
			windowID: id, windowIDs: ids, screen: screen, board: board,
			pointer: tilingOverlay.local(NSEvent.mouseLocation), target: nil)
		drag.fromBoard = fromBoard
		state.drag = drag
		precondition(ids.first == id || ids.contains(id), "the window picked up is dragged")
	}

	func moveDrag(to point: CGPoint) {
		guard var drag = state.drag else { return }
		precondition(!drag.windowIDs.isEmpty, "a drag carries a window")
		drag.pointer = tilingOverlay.local(point)
		drag.target = drag.board.target(at: drag.pointer, dragging: drag.windowIDs)
		dwell(on: &drag)
		state.drag = drag
		precondition(state.drag?.pointer == drag.pointer, "the drag follows the pointer")
		dragCursor(for: drag).set()
	}

	/// Resting on another display's chip in the board's header switches the board to that
	/// display after a moment; moving off it calls that off.
	private func dwell(on drag: inout WindowDrag) {
		let chip = drag.board.placement.displays.first {
			// At least the 20 pt minimum target, around the smaller chip.
			$0.rect.insetBy(dx: -4, dy: -4).contains(drag.pointer)
		}
		// On a display chip nothing is dropped, whatever's beneath it.
		if chip != nil { drag.target = nil }
		precondition(chip == nil || drag.target == nil, "a display chip is never a drop target")
		let hovered = chip?.display == drag.screen.displayUUID ? nil : chip?.display
		guard hovered != drag.hoveredDisplay else { return }
		drag.hoveredDisplay = hovered
		displayDwellWork?.cancel()
		displayDwellWork = nil
		guard let hovered else { return }
		let work = DispatchWorkItem { [weak self] in
			MainActor.assumeIsolated { self?.switchDrag(to: hovered) }
		}
		displayDwellWork = work
		precondition(drag.hoveredDisplay == hovered, "the dwell is for the display hovered")
		DispatchQueue.main.asyncAfter(deadline: .now() + Theme.Tiling.displayDwell, execute: work)
	}

	/// Points the board at another display: dropping then tiles there.
	private func switchDrag(to display: String) {
		displayDwellWork = nil
		guard var drag = state.drag, drag.hoveredDisplay == display, let frame = panelFrame,
			let screen = NSScreen.screen(uuid: display)
		else { return }
		precondition(screen.displayUUID == display, "the board pictures the display asked for")
		let placement = tilingOverlay.placement(
			picturing: screen, below: frame, presets: settings.tilingPresets)
		drag.screen = screen
		drag.hoveredDisplay = nil
		drag.board = TilingBoard(
			layout: tiling.layout(for: screen, windows: state.recentOrder),
			visible: screen.visibleFrameTopLeft, placement: placement,
			displayScale: screen.backingScaleFactor, options: settings.tilingOptions)
		drag.target = drag.board.target(at: drag.pointer, dragging: drag.windowIDs)
		drag.updatePreview()
		state.drag = drag
		precondition(state.drag?.hoveredDisplay == nil, "the dwell is spent")
		Haptics.confirm(if: settings.haptics)
	}

	func endDrag() {
		guard let drag = state.drag else { return }
		// The release also reaches the card as a click; this drag has handled it.
		if !drag.fromBoard { ignoresNextClick = true }
		let lands = drag.untiles || (drag.target != nil && drag.result != nil)
		cancelDrag(evaporating: !lands)
		precondition(state.drag == nil, "the drag is over")
		precondition(drag.fromBoard || ignoresNextClick, "the releasing click is handled")
		if drag.untiles {
			untile(drag.windowID)
			return releaseIfModifierUp()
		}
		guard let target = drag.target, let layout = drag.result
		else { return releaseIfModifierUp() }
		if drag.windowIDs.count > 1 { state.markedIDs = [] }
		let label: String = if case .preset(let preset, _) = target { preset.title } else { "Move" }
		applyTiling(
			layout, on: drag.board, screen: drag.screen, focusing: drag.windowID, label: label)
		showNotice(label == "Move" ? "Moved \(name(of: drag.windowID))" : label)
	}

	/// Right-click or Space: marks a window for tiling together, or unmarks it.
	func toggleMark(_ id: CGWindowID) {
		guard isActive, state.drag == nil,
			let window = state.windows.first(where: { $0.id == id }), WindowTiler.canTile(window)
		else { return }
		let wasMarked = state.markedIDs.contains(id)
		if let index = state.markedIDs.firstIndex(of: id) {
			state.markedIDs.remove(at: index)
		} else {
			state.markedIDs.append(id)
		}
		precondition(state.markedIDs.contains(id) != wasMarked, "the mark is toggled")
		precondition(Set(state.markedIDs).count == state.markedIDs.count, "a window is marked once")
		Haptics.confirm(if: settings.haptics)
	}

	/// The modifier and a number: lays out the screen the switcher is on with the board's
	/// `index`th preset. The windows dragged, else the marked ones, else the highlighted one
	/// go in its slots, main slot first.
	func tileWithPreset(at index: Int) {
		let presets = settings.tilingPresets
		guard isActive, presets.indices.contains(index) else { return }
		let preset = presets[index]
		precondition(index >= 0, "presets are counted from the first")
		let ids: [CGWindowID]
		if let drag = state.drag {
			ids = drag.windowIDs
			dragTracker.reset()
			cancelDrag()
		} else if state.markedIDs.contains(where: canTile) {
			ids = draggableMarks().filter(canTile)
		} else if let id = state.selectedID, canTile(id) {
			ids = [id]
		} else {
			return
		}
		precondition(state.drag == nil, "a drag is put down before tiling")
		tileAll(ids, with: preset)
	}

	/// Lays out the switcher's screen with `preset`, `ids` in its slots, main slot first
	/// (or in the empty slots, when the screen is already laid out that way).
	func tileAll(_ ids: [CGWindowID], with preset: TilingPreset) {
		guard isActive, let screen = panelScreen, !ids.isEmpty else { return }
		let board = TilingBoard.offscreen(
			on: screen, layout: tiling.layout(for: screen, windows: state.recentOrder),
			options: settings.tilingOptions)
		guard let slot = preset.slotOrder(mainShare: board.mainShare).first,
			let layout = board.filling(preset, with: ids)
				?? board.dropping(ids, on: .preset(preset, slot: slot))
		else { return }
		precondition(layout.contains(ids[0]), "the first window takes the main slot")
		state.markedIDs = []
		precondition(state.markedIDs.isEmpty, "marks are spent")
		applyTiling(layout, on: board, screen: screen, focusing: ids[0], label: preset.title)
		showNotice(preset.title + leftOutNote(before: board.layout, after: layout))
	}

	/// " · Helium left untiled" for tiled windows `after` doesn't keep, else nothing.
	private func leftOutNote(
		before: RiftLayout<CGWindowID>?, after: RiftLayout<CGWindowID>
	) -> String {
		let kept = Set(after.paneIDs)
		precondition(!kept.isEmpty, "a layout has a slot")
		let names = (before?.paneIDs ?? []).filter {
			!TilingSlot.isPlaceholder($0) && !kept.contains($0)
		}.compactMap { id in state.recentOrder.first { $0.id == id }?.appName }
		precondition(names.count <= (before?.paneIDs.count ?? 0), "only windows that were tiled")
		switch names.count {
		case 0: return ""
		case 1: return " · \(names[0]) left untiled"
		default: return " · \(names.count) windows left untiled"
		}
	}

	/// Shows `text` at the foot of the switcher, with an Undo button for the change just
	/// made (unless `offersUndo` is false), and has VoiceOver read it. It stays several
	/// seconds, longer with VoiceOver on, and as long as the pointer is on it.
	/// `isProblem` is for something that went wrong, which shows even with notes turned off.
	func showNotice(_ text: String, offersUndo: Bool = true, isProblem: Bool = false) {
		trace("notice \(text)")
		guard isActive else { return }
		// Notes turned off: VoiceOver still hears what happened.
		guard isProblem || settings.tilingShowsNotes else {
			if NSWorkspace.shared.isVoiceOverEnabled { announce(text) }
			return
		}
		precondition(!text.isEmpty, "a notice says something")
		noticeSerial += 1
		let note = TilingNote(
			text: text, undoLabel: offersUndo ? tiling.undoLabel : nil, serial: noticeSerial)
		precondition(state.tilingNotice != note, "each notice is new")
		state.tilingNotice = note
		state.isNoticeDue = false
		state.isHoldingNotice = false
		announce(text)
		let seconds: TimeInterval = NSWorkspace.shared.isVoiceOverEnabled ? 12 : 6
		dismissNotice(note, after: seconds)
	}

	private func announce(_ text: String) {
		precondition(!text.isEmpty, "an announcement says something")
		precondition(Thread.isMainThread, "announcements go out from the main thread")
		Announcement.post(text)
	}

	private func dismissNotice(_ note: TilingNote, after seconds: TimeInterval) {
		precondition(seconds > 0, "a notice stays a moment")
		precondition(note.serial <= noticeSerial, "the notice was shown")
		// How long a note shows is a choice of reading time, not a wait for anything.
		DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
			guard let self, self.state.tilingNotice == note else { return }
			// Still being read or reached for: it goes when the pointer leaves it.
			if self.state.isHoldingNotice {
				self.state.isNoticeDue = true
			} else {
				self.state.tilingNotice = nil
			}
		}
	}

	/// Undoes the last tiling change (the note's Undo button, a menu, or a right-click
	/// outside the switcher when that's turned on).
	func undoTiling() {
		tiling.undo { [weak self] label in
			self?.showNotice(label.map { "Undid \($0)" } ?? "Nothing to undo")
		}
	}

	/// A window's app name, for notes and menus.
	func name(of id: CGWindowID) -> String {
		state.recentOrder.first { $0.id == id }?.appName ?? "Window"
	}

	func canTile(_ id: CGWindowID) -> Bool {
		state.windows.first { $0.id == id }.map(WindowTiler.canTile) ?? false
	}

	/// The marked windows still in the session, in the order they were marked: the order
	/// they fill a preset's slots (left to right) or sit side by side.
	private func draggableMarks() -> [CGWindowID] {
		let present = Set(state.windows.map(\.id))
		return state.markedIDs.filter(present.contains)
	}

	/// Puts the dragged window down without tiling anything. The board stays if the
	/// screen is tiled (it was showing before the drag).
	/// With `evaporating`, the windows fade out where they were let go, showing that
	/// nothing landed.
	func cancelDrag(evaporating: Bool = false) {
		displayDwellWork?.cancel()
		displayDwellWork = nil
		guard let drag = state.drag else { return }
		precondition(displayDwellWork == nil, "no display switch is pending")
		state.drag = nil
		NSCursor.arrow.set()
		precondition(state.drag == nil, "the drag is put down")
		if evaporating {
			noticeSerial += 1
			state.evaporating = EvaporatingDrag(
				windowIDs: [drag.windowID] + drag.windowIDs.filter { $0 != drag.windowID },
				point: drag.pointer, serial: noticeSerial)
			// The overlay says when the fade is done: see `evaporationFinished`.
		}
		if state.board == nil {
			if !evaporating { tilingOverlay.hide() }
			if drag.fromBoard { hideBoardTiles() }
		} else {
			showBoardDividers()
		}
	}

	/// The pointer for a drag: a puff of smoke when letting go untiles the window, "not
	/// allowed" over its own tile, the closed hand otherwise.
	private func dragCursor(for drag: WindowDrag) -> NSCursor {
		if drag.untiles { return .disappearingItem }
		precondition(state.drag != nil, "the cursor is for a drag in progress")
		let slack = Theme.Tiling.boardSlack
		precondition(slack >= 0, "the board's slack is never negative")
		let overBoard = drag.board.rect.insetBy(dx: -slack, dy: -slack).contains(drag.pointer)
		let overChip = drag.board.placement.displays.contains {
			$0.rect.insetBy(dx: -4, dy: -4).contains(drag.pointer)
		}
		if drag.target == nil, overBoard, !overChip { return .operationNotAllowed }
		return .closedHand
	}

	/// Saves and applies `layout`, moving every window in it to its frame.
	private func applyTiling(
		_ layout: RiftLayout<CGWindowID>, on board: TilingBoard, screen: NSScreen,
		focusing id: CGWindowID, label: String
	) {
		precondition(!label.isEmpty, "every change is named for undo")
		state.selectedID = id
		tiling.apply(layout, on: board, screen: screen, windows: state.recentOrder, label: label)
		precondition(state.selectedID == id, "the tiled window stays highlighted")
		releaseIfModifierUp()
	}

	/// How long a gap or margin slider is still before the windows are re-placed.
	static let spacingSettle: TimeInterval = 0.15

	/// Re-places every tiled window when the gap or margin has changed (after a short
	/// pause, while a slider is still moving).
	func retileIfSpacingChanged() {
		let spacing = (gap: settings.tilingGap, margin: settings.tilingMargin)
		guard spacing != tilingSpacing else { return }
		tilingSpacing = spacing
		precondition(spacing.gap.isFinite, "the gap is a size")
		retileWork?.cancel()
		let work = DispatchWorkItem { [weak self] in
			MainActor.assumeIsolated { self?.tiling.retileAll() }
		}
		retileWork = work
		precondition(retileWork === work, "only the latest change retiles")
		// A debounce: one retile once the slider stops.
		DispatchQueue.main.asyncAfter(deadline: .now() + Self.spacingSettle, execute: work)
	}

	/// Letting go of the modifier mid-drag doesn't end the session; once the drop is done it
	/// does, switching to the highlighted (just dropped) window.
	func releaseIfModifierUp() {
		if switchesOnRelease, !modifierPhysicallyHeld { commit() }
	}
}

extension SwitcherController: DragTrackerDelegate {
	func dragCandidate() -> CGWindowID? {
		guard isActive, !state.isShowingSettings, let id = pointerWindowID,
			let window = state.windows.first(where: { $0.id == id }),
			WindowTiler.canTile(window)
		else { return nil }
		precondition(state.windows.contains { $0.id == id }, "the card is in this session")
		precondition(canTile(id), "only tileable windows are picked up")
		return id
	}

	func isSwitcherWindow(_ window: NSWindow?) -> Bool { panelOwns(window) }

	func pressed() { ignoresNextClick = false }

	func rightClicked(_ event: NSEvent) {
		guard let id = pointerWindowID, let view = event.window?.contentView else { return }
		precondition(event.type == .rightMouseDown, "only a right-click opens this")
		precondition(isActive, "right-clicks are tracked during a session")
		// Marking by default; the menu when that's turned on. Option swaps the two.
		let opensMenu = settings.tilingRightClickMenu != event.modifierFlags.contains(.option)
		if opensMenu {
			showMenu(for: id, onBoard: false, event: event, in: view)
		} else {
			toggleMark(id)
		}
	}

	func dragBegan(_ id: CGWindowID) { beginDrag(id, fromBoard: false) }

	func dragMoved(to location: CGPoint) { moveDrag(to: location) }

	func dragEnded() { endDrag() }
}

extension SwitcherController: TilingOverlayDelegate {
	func evaporationFinished(serial: Int) {
		guard state.evaporating?.serial == serial else { return }
		state.evaporating = nil
		if state.drag == nil, state.board == nil { tilingOverlay.hide() }
		precondition(state.evaporating == nil, "the faded windows are gone")
	}
}
