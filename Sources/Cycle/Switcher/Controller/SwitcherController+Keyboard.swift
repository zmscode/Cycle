import AppKit
import CycleCore

/// The event tap's keys: Tab and the modifier drive the session, arrows move, typing
/// filters, Escape backs out one step at a time.
extension SwitcherController: KeyboardTapDelegate {
	/// What a key press means to the session, read once from the event.
	struct KeyPress {
		let keyCode: CGKeyCode
		let flags: CGEventFlags
		let modifier: InitializerModifier
		var modifierHeld: Bool { flags.contains(modifier.flag) }
		var shift: Bool { flags.contains(.maskShift) }
	}

	func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
		let key = KeyPress(
			keyCode: CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode)),
			flags: event.flags,
			modifier: ownsKeyboard ? session.modifier : settings.modifier)
		precondition(
			key.modifier == session.modifier || !ownsKeyboard, "a session keeps its modifier")
		precondition(ownsKeyboard || phase != .active, "an active session owns the keyboard")
		switch type {
		case .flagsChanged:
			// Releasing the initializer commits the highlighted window. The release itself
			// passes through so the system's modifier state stays right.
			// Searching holds the session open (DockDoor's `_searchHoldsSession`).
			if ownsKeyboard, !key.modifierHeld, holdsOnModifier {
				commit()
			}
			return false
		case .keyDown:
			return keyDown(key, event)
		case .keyUp:
			let isTyping = state.isShowingSettings && settingsPanel.settings.isEditingText
			return ownsKeyboard && !isTyping
		case .rightMouseDown:
			return phase == .active && rightClicked(at: event.location)
		case .scrollWheel:
			return scrollWheel(event)
		default:
			return false
		}
	}

	/// Whether the tap swallows a key press.
	private func keyDown(_ key: KeyPress, _ event: CGEvent) -> Bool {
		// A release the tap never saw: finish the session and let this key through.
		// The key event's own flags count too: only when both say the modifier is up.
		if ownsKeyboard, holdsOnModifier, !key.modifierHeld, !modifierPhysicallyHeld {
			commit()
			return false
		}
		if key.keyCode == Key.tab, key.modifierHeld, onlyInitializer(key.flags, key.modifier) {
			if ownsKeyboard { step(key.shift ? -1 : 1) } else { begin(backward: key.shift) }
			return true
		}
		if !ownsKeyboard, key.keyCode == Key.escape, settingsPanel.isVisible {
			settingsPanel.close()
			return true
		}
		guard ownsKeyboard else { return false }
		// Typing a preset's name in settings: keys go to the text field (Escape still
		// closes settings).
		let isTyping = state.isShowingSettings && settingsPanel.settings.isEditingText
		if isTyping, key.keyCode != Key.escape {
			return false
		}
		precondition(phase != .idle, "only a session owns the keyboard")
		// Until the list arrives only navigation and Escape mean anything.
		if phase == .loading {
			loadingKeyDown(key.keyCode)
		} else {
			sessionKeyDown(key, event)
		}
		// While a session is open every key belongs to it.
		return true
	}

	private func loadingKeyDown(_ keyCode: CGKeyCode) {
		precondition(phase == .loading, "the list is still on its way")
		switch keyCode {
		case Key.escape: cancel()
		case Key.returnKey, Key.keypadEnter: commit()
		case Key.left: move(.left)
		case Key.right: move(.right)
		case Key.up: move(.up)
		case Key.down: move(.down)
		default: break
		}
		precondition(phase != .active, "keys never finish loading the list")
	}

	private func sessionKeyDown(_ key: KeyPress, _ event: CGEvent) {
		precondition(phase == .active, "the list has arrived")
		let before = generation
		switch key.keyCode {
		case Key.escape: escape()
		case Key.returnKey, Key.keypadEnter: commit()
		case Key.left: move(.left)
		case Key.right: move(.right)
		case Key.up: move(.up)
		case Key.down: move(.down)
		case Key.delete:
			if !state.searchQuery.isEmpty { setQuery(String(state.searchQuery.dropLast())) }
		case Key.tab: step(key.shift ? -1 : 1)
		case Key.grave: stepWithinApp(key.shift ? -1 : 1)
		case Key.space where state.searchQuery.isEmpty:
			// Space marks the highlighted window for tiling (once typing has started it's
			// part of the query).
			if let id = state.selectedID { toggleMark(id) }
		case let code where key.modifierHeld && Key.digits.contains(code):
			// The modifier and 1–9: the board's presets, in order.
			tileWithPreset(at: Key.digits.firstIndex(of: code) ?? 0)
		default:
			// Typing filters: letters, digits and the like go into the query. There are
			// no letter shortcuts, so nothing else claims them.
			if let text = Self.typedText(event),
				!(state.searchQuery.isEmpty && text.allSatisfy(\.isWhitespace))
			{
				setQuery(state.searchQuery + text)
			}
		}
		precondition(generation >= before, "generations only move forward")
	}

	/// Escape backs out one step: the drag, settings, the query, the marks, the session.
	private func escape() {
		let before = state.markedIDs.count
		if state.drag != nil {
			dragTracker.reset()
			cancelDrag()
			precondition(state.drag == nil, "the drag is dropped")
		} else if state.isShowingSettings {
			closeSettings()
		} else if !state.searchQuery.isEmpty {
			setQuery("")
		} else if !state.markedIDs.isEmpty {
			state.markedIDs = []
		} else {
			cancel()
		}
		precondition(state.markedIDs.count <= before, "escape never marks a window")
	}

	private func scrollWheel(_ event: CGEvent) -> Bool {
		precondition(event.type == .scrollWheel, "only wheel events scroll")
		guard ownsKeyboard else { return false }
		precondition(phase != .idle, "only a session owns the keyboard")
		// Over a list too long for the panel, the wheel scrolls the list itself (so the
		// window wanted can be found and clicked), unless it's rotating dragged windows
		// through a preset's slots.
		if state.drag?.rotatesSlots != true, panel.contentScrolls,
			let frame = panelFrame, frame.contains(Self.appKitPoint(event.location))
		{
			return false
		}
		scrolled(event)
		precondition(ownsKeyboard || phase == .idle, "scrolling ends a session only by committing")
		// Swallowed, so the window underneath doesn't scroll as well.
		return true
	}

	/// Releasing the modifier ends the session, switching to the highlighted window — a
	/// filtered one included (not while settings are open, or in confirm mode).
	var holdsOnModifier: Bool {
		switchesOnRelease && state.drag == nil && !isShowingMenu
	}

	/// The session ends when the modifier is let go (not in confirm mode or with settings
	/// open). A drag in progress holds it open until the drop.
	var switchesOnRelease: Bool {
		session.mode == .onKeyRelease && !state.isShowingSettings
	}

	/// The modifier's actual state, read from the event system rather than inferred from
	/// the events the tap happened to see.
	var modifierPhysicallyHeld: Bool {
		CGEventSource.flagsState(.combinedSessionState).contains(session.modifier.flag)
	}

	/// Tab with the initializer, optionally Shift, and no other primary modifier.
	func onlyInitializer(_ flags: CGEventFlags, _ modifier: InitializerModifier) -> Bool {
		let others: [CGEventFlags] = [.maskCommand, .maskAlternate, .maskControl].filter {
			$0 != modifier.flag
		}
		precondition(others.count < 3, "the initializer is one of the primary modifiers")
		precondition(!others.contains(modifier.flag), "the initializer itself is allowed")
		return others.allSatisfy { !flags.contains($0) }
	}

	/// A window-server point (top-left of the main screen, y down) in AppKit coordinates.
	static func appKitPoint(_ point: CGPoint) -> CGPoint {
		let height = NSScreen.screens.first?.frame.height ?? 0
		return CGPoint(x: point.x, y: height - point.y)
	}

	static func typedText(_ event: CGEvent) -> String? {
		var length = 0
		var chars = [UniChar](repeating: 0, count: 8)
		// P9 exception: this call MAY take pointers, because the event gives its text no other
		// way. `maxStringLength` MUST be the buffer's own length.
		unsafe event.keyboardGetUnicodeString(
			maxStringLength: chars.count, actualStringLength: &length, unicodeString: &chars)
		// The event says how much it filled; never read past the buffer whatever it says.
		let count = min(length, chars.count)
		guard count > 0 else { return nil }
		let text = String(decoding: chars.prefix(count), as: UTF16.self)
		precondition(text.utf16.count == count, "every unit read is kept")
		return text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
			? text : nil
	}
}
