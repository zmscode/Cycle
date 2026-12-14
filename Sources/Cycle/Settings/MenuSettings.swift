import Observation

/// The settings the settings panel edits, observable so tiles update as they change.
/// Each property writes through to `Settings` (`cycle.config`) and reports the change, so an
/// open switcher can redraw at once.
@MainActor
protocol MenuSettingsObserver: AnyObject {
	/// A setting changed in the panel.
	func settingsChanged()
}

@Observable
@MainActor
final class MenuSettings {
	/// Told after each change, so an open switcher can redraw.
	@ObservationIgnored weak var observer: (any MenuSettingsObserver)?
	/// Changes reported so far; reloading from the file reports each value that differs.
	@ObservationIgnored private(set) var changeCount = 0

	private func changed() {
		changeCount += 1
		observer?.settingsChanged()
	}

	var layout = Settings.layout {
		didSet {
			Settings.layout = layout
			changed()
		}
	}

	var modifier = Settings.modifier {
		didSet {
			Settings.modifier = modifier
			changed()
		}
	}

	var keepOpenUntilReturn = Settings.activationMode == .onConfirmation {
		didSet {
			Settings.activationMode = keepOpenUntilReturn ? .onConfirmation : .onKeyRelease
			changed()
		}
	}

	var currentSpaceOnly = Settings.currentSpaceOnly {
		didSet {
			Settings.currentSpaceOnly = currentSpaceOnly
			changed()
		}
	}

	var includeHiddenWindows = Settings.includeHiddenWindows {
		didSet {
			Settings.includeHiddenWindows = includeHiddenWindows
			changed()
		}
	}

	var showWindowlessApps = Settings.showWindowlessApps {
		didSet {
			Settings.showWindowlessApps = showWindowlessApps
			changed()
		}
	}

	var tilingGap = Settings.tilingGap {
		didSet {
			Settings.tilingGap = tilingGap
			changed()
		}
	}

	var tilingMargin = Settings.tilingMargin {
		didSet {
			Settings.tilingMargin = tilingMargin
			changed()
		}
	}

	var tilingMainShare = Settings.tilingMainShare {
		didSet {
			Settings.tilingMainShare = tilingMainShare
			changed()
		}
	}

	var tilingPresets = Settings.tilingPresets {
		didSet {
			Settings.tilingPresets = tilingPresets
			changed()
		}
	}

	var tilingCustomPresets = Settings.tilingCustomPresets {
		didSet {
			Settings.tilingCustomPresets = tilingCustomPresets
			changed()
		}
	}

	/// A name field (the preset editor's, or a new workspace's) has the keyboard: the
	/// switcher lets keys through.
	@ObservationIgnored var isEditingText = false

	var tilingFillsGaps = Settings.tilingFillsGaps {
		didSet {
			Settings.tilingFillsGaps = tilingFillsGaps
			changed()
		}
	}

	var tilingRestoresLayouts = Settings.tilingRestoresLayouts {
		didSet {
			Settings.tilingRestoresLayouts = tilingRestoresLayouts
			changed()
		}
	}

	var tilingShowsDividers = Settings.tilingShowsDividers {
		didSet {
			Settings.tilingShowsDividers = tilingShowsDividers
			changed()
		}
	}

	var tilingAnimates = Settings.tilingAnimates {
		didSet {
			Settings.tilingAnimates = tilingAnimates
			changed()
		}
	}

	var tilingAnimationDuration = Settings.tilingAnimationDuration {
		didSet {
			Settings.tilingAnimationDuration = tilingAnimationDuration
			changed()
		}
	}

	var showPreviews = Settings.showPreviews {
		didSet {
			Settings.showPreviews = showPreviews
			changed()
		}
	}

	var showMenuBarIcon = Settings.showMenuBarIcon {
		didSet {
			Settings.showMenuBarIcon = showMenuBarIcon
			changed()
		}
	}

	var haptics = Settings.haptics {
		didSet {
			Settings.haptics = haptics
			changed()
		}
	}

	var tilingRightClickUndo = Settings.tilingRightClickUndo {
		didSet {
			Settings.tilingRightClickUndo = tilingRightClickUndo
			changed()
		}
	}

	var tilingRightClickMenu = Settings.tilingRightClickMenu {
		didSet {
			Settings.tilingRightClickMenu = tilingRightClickMenu
			changed()
		}
	}

	var tilingShowsNotes = Settings.tilingShowsNotes {
		didSet {
			Settings.tilingShowsNotes = tilingShowsNotes
			changed()
		}
	}

	var tilingWorkspaces = Settings.tilingWorkspaces {
		didSet {
			Settings.tilingWorkspaces = tilingWorkspaces
			changed()
		}
	}

	/// Picks up settings changed outside the panel (`cycle.config` edited by hand).
	func reload() {
		let before = changeCount
		func sync<T: Equatable>(_ path: ReferenceWritableKeyPath<MenuSettings, T>, _ value: T) {
			if self[keyPath: path] != value { self[keyPath: path] = value }
		}
		sync(\.layout, Settings.layout)
		sync(\.modifier, Settings.modifier)
		sync(\.keepOpenUntilReturn, Settings.activationMode == .onConfirmation)
		sync(\.currentSpaceOnly, Settings.currentSpaceOnly)
		sync(\.includeHiddenWindows, Settings.includeHiddenWindows)
		sync(\.showWindowlessApps, Settings.showWindowlessApps)
		sync(\.tilingGap, Settings.tilingGap)
		sync(\.tilingMargin, Settings.tilingMargin)
		sync(\.tilingMainShare, Settings.tilingMainShare)
		sync(\.tilingCustomPresets, Settings.tilingCustomPresets)
		sync(\.tilingPresets, Settings.tilingPresets)
		sync(\.tilingFillsGaps, Settings.tilingFillsGaps)
		sync(\.tilingRestoresLayouts, Settings.tilingRestoresLayouts)
		sync(\.tilingShowsDividers, Settings.tilingShowsDividers)
		sync(\.tilingAnimates, Settings.tilingAnimates)
		sync(\.tilingAnimationDuration, Settings.tilingAnimationDuration)
		sync(\.tilingWorkspaces, Settings.tilingWorkspaces)
		sync(\.haptics, Settings.haptics)
		sync(\.showPreviews, Settings.showPreviews)
		sync(\.showMenuBarIcon, Settings.showMenuBarIcon)
		sync(\.tilingRightClickUndo, Settings.tilingRightClickUndo)
		sync(\.tilingRightClickMenu, Settings.tilingRightClickMenu)
		sync(\.tilingShowsNotes, Settings.tilingShowsNotes)
		assert(changeCount >= before, "changes only add up")
		assert(tilingGap == Settings.tilingGap, "the panel shows the file's values")
	}
}
