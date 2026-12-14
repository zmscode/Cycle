import Foundation

/// The switcher's settings in `cycle.config`.
package struct SwitcherConfig: Codable, Equatable {
	/// The modifier held with Tab: "command", "option" or "control".
	package var modifier = InitializerModifier.command.rawValue
	/// "onKeyRelease" switches when the modifier is let go; "onConfirmation" waits for
	/// Return or a click.
	package var activationMode = ActivationMode.onKeyRelease.rawValue
	/// "grouped", "grid" or "list".
	package var layout = SwitcherStyle.grouped.rawValue
	package var currentSpaceOnly = false
	package var includeHiddenWindows = true
	package var showWindowlessApps = false
	/// Seconds before the panel appears; a quicker tap-and-release switches without it.
	package var panelDelay = 0.12
	/// Window previews (thumbnails). Off: cards show app icons, nothing is captured, and
	/// Screen Recording isn't needed.
	package var showPreviews = true
	/// An icon in the menu bar with Cycle's menu (settings, workspaces, quit).
	package var showMenuBarIcon = true
	/// Trackpad haptics (marking, snapping, switching the board's display).
	package var haptics = true

	package init() {}

	package init(from decoder: Decoder) throws {
		let container = try LenientContainer(decoder, keyedBy: CodingKeys.self)
		let defaults = SwitcherConfig()
		modifier = container.value(.modifier, default: defaults.modifier)
		activationMode = container.value(.activationMode, default: defaults.activationMode)
		layout = container.value(.layout, default: defaults.layout)
		currentSpaceOnly = container.value(.currentSpaceOnly, default: defaults.currentSpaceOnly)
		includeHiddenWindows = container.value(
			.includeHiddenWindows, default: defaults.includeHiddenWindows)
		showWindowlessApps = container.value(
			.showWindowlessApps, default: defaults.showWindowlessApps)
		panelDelay = container.value(.panelDelay, default: defaults.panelDelay)
		haptics = container.value(.haptics, default: defaults.haptics)
		showPreviews = container.value(.showPreviews, default: defaults.showPreviews)
		showMenuBarIcon = container.value(.showMenuBarIcon, default: defaults.showMenuBarIcon)
		precondition(panelDelay.isFinite, "JSON has no infinite numbers")
		precondition(
			container.contains(.modifier) || modifier == defaults.modifier, "missing is default")
	}
}
