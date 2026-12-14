import CycleCore
import Foundation

/// User settings, kept in `cycle.config` (see `ConfigStore`). A view onto the one store
/// the app delegate makes; copies share it.
struct Settings: Sendable {
	let store: ConfigStore

	private var switcher: SwitcherConfig { store.config.switcher }
	private var tiling: TilingConfig { store.config.tiling }

	var modifier: InitializerModifier {
		get { InitializerModifier(rawValue: switcher.modifier) ?? .command }
		nonmutating set { store.update { $0.switcher.modifier = newValue.rawValue } }
	}

	var activationMode: ActivationMode {
		get { ActivationMode(rawValue: switcher.activationMode) ?? .onKeyRelease }
		nonmutating set { store.update { $0.switcher.activationMode = newValue.rawValue } }
	}

	var currentSpaceOnly: Bool {
		get { switcher.currentSpaceOnly }
		nonmutating set { store.update { $0.switcher.currentSpaceOnly = newValue } }
	}

	/// The switcher layout.
	var layout: SwitcherStyle {
		get { SwitcherStyle(rawValue: switcher.layout) ?? .grouped }
		nonmutating set { store.update { $0.switcher.layout = newValue.rawValue } }
	}

	var showWindowlessApps: Bool {
		get { switcher.showWindowlessApps }
		nonmutating set { store.update { $0.switcher.showWindowlessApps = newValue } }
	}

	var includeHiddenWindows: Bool {
		get { switcher.includeHiddenWindows }
		nonmutating set { store.update { $0.switcher.includeHiddenWindows = newValue } }
	}

	/// Delay before the panel appears; a quicker tap-and-release switches without it
	/// (DockDoor's `WindowSwitcherPreviewTiming.fastTap`).
	var panelDelay: TimeInterval {
		get { max(switcher.panelDelay, 0) }
		nonmutating set { store.update { $0.switcher.panelDelay = newValue } }
	}

	/// Window previews. Off: icons instead, no captures, no Screen Recording needed.
	var showPreviews: Bool {
		get { switcher.showPreviews }
		nonmutating set { store.update { $0.switcher.showPreviews = newValue } }
	}

	/// An icon in the menu bar with Cycle's menu.
	var showMenuBarIcon: Bool {
		get { switcher.showMenuBarIcon }
		nonmutating set { store.update { $0.switcher.showMenuBarIcon = newValue } }
	}

	/// Trackpad haptics.
	var haptics: Bool {
		get { switcher.haptics }
		nonmutating set { store.update { $0.switcher.haptics = newValue } }
	}

	/// A right-click outside the switcher undoes the last tiling change.
	var tilingRightClickUndo: Bool {
		get { tiling.rightClickUndo }
		nonmutating set { store.update { $0.tiling.rightClickUndo = newValue } }
	}

	/// A right-click on a card opens the tiling menu rather than marking the window.
	var tilingRightClickMenu: Bool {
		get { tiling.rightClickMenu }
		nonmutating set { store.update { $0.tiling.rightClickMenu = newValue } }
	}

	/// A note with Undo after each tiling change.
	var tilingShowsNotes: Bool {
		get { tiling.showNotes }
		nonmutating set { store.update { $0.tiling.showNotes = newValue } }
	}

	/// Space between tiled windows, in points.
	var tilingGap: Double {
		get { max(tiling.gap, 0) }
		nonmutating set { store.update { $0.tiling.gap = newValue } }
	}

	/// Space between tiled windows and the screen's edges, in points.
	var tilingMargin: Double {
		get { max(tiling.margin, 0) }
		nonmutating set { store.update { $0.tiling.margin = newValue } }
	}

	/// The main window's share of the width in the Main + Stack and Centre presets.
	/// The tiling values a board lays windows out with.
	var tilingOptions: TilingOptions {
		TilingOptions(margin: tiling.margin, gap: tiling.gap, mainShare: tiling.mainShare)
	}

	var tilingMainShare: Double {
		get { min(max(tiling.mainShare, 0.3), 0.8) }
		nonmutating set { store.update { $0.tiling.mainShare = newValue } }
	}

	/// The presets shown on the tiling board, in the order ⌘1, ⌘2… apply them. Unknown
	/// names are skipped.
	var tilingPresets: [TilingPreset] {
		get {
			var seen = Set<String>()
			let customs = tiling.customPresets
			let presets = tiling.presets.compactMap { TilingPreset.named($0, customs: customs) }
				.filter { seen.insert($0.id).inserted }
			precondition(
				presets.count <= tiling.presets.count, "unknown names are dropped, not added")
			precondition(seen.count == presets.count, "each preset is shown once")
			return presets
		}
		nonmutating set { store.update { $0.tiling.presets = newValue.map(\.id) } }
	}

	/// Presets made in the editor (shown on the board only once turned on in `tilingPresets`).
	var tilingCustomPresets: [CustomPreset] {
		get { tiling.customPresets }
		nonmutating set { store.update { $0.tiling.customPresets = newValue } }
	}

	/// Close gaps when a tiled window closes or its app quits.
	var tilingFillsGaps: Bool {
		get { tiling.fillGaps }
		nonmutating set { store.update { $0.tiling.fillGaps = newValue } }
	}

	/// Put remembered layouts back when Cycle starts and when a tiled app reopens.
	var tilingRestoresLayouts: Bool {
		get { tiling.restoreLayouts }
		nonmutating set { store.update { $0.tiling.restoreLayouts = newValue } }
	}

	/// Grips in the gaps between tiled windows, for resizing them.
	var tilingShowsDividers: Bool {
		get { tiling.showDividers }
		nonmutating set { store.update { $0.tiling.showDividers = newValue } }
	}

	/// Windows glide into place rather than jumping.
	var tilingAnimates: Bool {
		get { tiling.animate }
		nonmutating set { store.update { $0.tiling.animate = newValue } }
	}

	/// How long windows take to glide into place, in seconds (0.05–0.3).
	var tilingAnimationDuration: Double {
		get { min(max(tiling.animationDuration, 0.05), 0.3) }
		nonmutating set { store.update { $0.tiling.animationDuration = newValue } }
	}

	/// Named layouts across every display, to put back later.
	var tilingWorkspaces: [Workspace] {
		get { tiling.workspaces }
		nonmutating set { store.update { $0.tiling.workspaces = newValue } }
	}
}
