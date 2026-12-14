import CycleCore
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
	/// Where each change is written.
	@ObservationIgnored let settings: Settings

	init(settings: Settings) {
		self.settings = settings
		self.layout = settings.layout
		self.modifier = settings.modifier
		self.keepOpenUntilReturn = settings.activationMode == .onConfirmation
		self.currentSpaceOnly = settings.currentSpaceOnly
		self.includeHiddenWindows = settings.includeHiddenWindows
		self.showWindowlessApps = settings.showWindowlessApps
		self.tilingGap = settings.tilingGap
		self.tilingMargin = settings.tilingMargin
		self.tilingMainShare = settings.tilingMainShare
		self.tilingPresets = settings.tilingPresets
		self.tilingCustomPresets = settings.tilingCustomPresets
		self.tilingFillsGaps = settings.tilingFillsGaps
		self.tilingRestoresLayouts = settings.tilingRestoresLayouts
		self.tilingShowsDividers = settings.tilingShowsDividers
		self.tilingAnimates = settings.tilingAnimates
		self.tilingAnimationDuration = settings.tilingAnimationDuration
		self.showPreviews = settings.showPreviews
		self.showMenuBarIcon = settings.showMenuBarIcon
		self.haptics = settings.haptics
		self.tilingRightClickUndo = settings.tilingRightClickUndo
		self.tilingRightClickMenu = settings.tilingRightClickMenu
		self.tilingShowsNotes = settings.tilingShowsNotes
		self.tilingWorkspaces = settings.tilingWorkspaces
		precondition(tilingGap == settings.tilingGap, "the panel starts at the file's values")
	}

	private func changed() {
		changeCount += 1
		observer?.settingsChanged()
	}

	var layout: SwitcherStyle {
		didSet {
			settings.layout = layout
			changed()
		}
	}

	var modifier: InitializerModifier {
		didSet {
			settings.modifier = modifier
			changed()
		}
	}

	var keepOpenUntilReturn: Bool {
		didSet {
			settings.activationMode = keepOpenUntilReturn ? .onConfirmation : .onKeyRelease
			changed()
		}
	}

	var currentSpaceOnly: Bool {
		didSet {
			settings.currentSpaceOnly = currentSpaceOnly
			changed()
		}
	}

	var includeHiddenWindows: Bool {
		didSet {
			settings.includeHiddenWindows = includeHiddenWindows
			changed()
		}
	}

	var showWindowlessApps: Bool {
		didSet {
			settings.showWindowlessApps = showWindowlessApps
			changed()
		}
	}

	var tilingGap: Double {
		didSet {
			settings.tilingGap = tilingGap
			changed()
		}
	}

	var tilingMargin: Double {
		didSet {
			settings.tilingMargin = tilingMargin
			changed()
		}
	}

	var tilingMainShare: Double {
		didSet {
			settings.tilingMainShare = tilingMainShare
			changed()
		}
	}

	var tilingPresets: [TilingPreset] {
		didSet {
			settings.tilingPresets = tilingPresets
			changed()
		}
	}

	var tilingCustomPresets: [CustomPreset] {
		didSet {
			settings.tilingCustomPresets = tilingCustomPresets
			changed()
		}
	}

	/// A name field (the preset editor's, or a new workspace's) has the keyboard: the
	/// switcher lets keys through.
	@ObservationIgnored var isEditingText = false

	var tilingFillsGaps: Bool {
		didSet {
			settings.tilingFillsGaps = tilingFillsGaps
			changed()
		}
	}

	var tilingRestoresLayouts: Bool {
		didSet {
			settings.tilingRestoresLayouts = tilingRestoresLayouts
			changed()
		}
	}

	var tilingShowsDividers: Bool {
		didSet {
			settings.tilingShowsDividers = tilingShowsDividers
			changed()
		}
	}

	var tilingAnimates: Bool {
		didSet {
			settings.tilingAnimates = tilingAnimates
			changed()
		}
	}

	var tilingAnimationDuration: Double {
		didSet {
			settings.tilingAnimationDuration = tilingAnimationDuration
			changed()
		}
	}

	var showPreviews: Bool {
		didSet {
			settings.showPreviews = showPreviews
			changed()
		}
	}

	var showMenuBarIcon: Bool {
		didSet {
			settings.showMenuBarIcon = showMenuBarIcon
			changed()
		}
	}

	var haptics: Bool {
		didSet {
			settings.haptics = haptics
			changed()
		}
	}

	var tilingRightClickUndo: Bool {
		didSet {
			settings.tilingRightClickUndo = tilingRightClickUndo
			changed()
		}
	}

	var tilingRightClickMenu: Bool {
		didSet {
			settings.tilingRightClickMenu = tilingRightClickMenu
			changed()
		}
	}

	var tilingShowsNotes: Bool {
		didSet {
			settings.tilingShowsNotes = tilingShowsNotes
			changed()
		}
	}

	var tilingWorkspaces: [Workspace] {
		didSet {
			settings.tilingWorkspaces = tilingWorkspaces
			changed()
		}
	}

	/// Picks up settings changed outside the panel (`cycle.config` edited by hand).
	func reload() {
		let before = changeCount
		func sync<T: Equatable>(_ path: ReferenceWritableKeyPath<MenuSettings, T>, _ value: T) {
			if self[keyPath: path] != value { self[keyPath: path] = value }
		}
		sync(\.layout, settings.layout)
		sync(\.modifier, settings.modifier)
		sync(\.keepOpenUntilReturn, settings.activationMode == .onConfirmation)
		sync(\.currentSpaceOnly, settings.currentSpaceOnly)
		sync(\.includeHiddenWindows, settings.includeHiddenWindows)
		sync(\.showWindowlessApps, settings.showWindowlessApps)
		sync(\.tilingGap, settings.tilingGap)
		sync(\.tilingMargin, settings.tilingMargin)
		sync(\.tilingMainShare, settings.tilingMainShare)
		sync(\.tilingCustomPresets, settings.tilingCustomPresets)
		sync(\.tilingPresets, settings.tilingPresets)
		sync(\.tilingFillsGaps, settings.tilingFillsGaps)
		sync(\.tilingRestoresLayouts, settings.tilingRestoresLayouts)
		sync(\.tilingShowsDividers, settings.tilingShowsDividers)
		sync(\.tilingAnimates, settings.tilingAnimates)
		sync(\.tilingAnimationDuration, settings.tilingAnimationDuration)
		sync(\.tilingWorkspaces, settings.tilingWorkspaces)
		sync(\.haptics, settings.haptics)
		sync(\.showPreviews, settings.showPreviews)
		sync(\.showMenuBarIcon, settings.showMenuBarIcon)
		sync(\.tilingRightClickUndo, settings.tilingRightClickUndo)
		sync(\.tilingRightClickMenu, settings.tilingRightClickMenu)
		sync(\.tilingShowsNotes, settings.tilingShowsNotes)
		precondition(changeCount >= before, "changes only add up")
		precondition(tilingGap == settings.tilingGap, "the panel shows the file's values")
	}
}
