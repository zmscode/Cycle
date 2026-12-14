import AppKit
import CycleCore
import SwiftUI

/// Trackpad haptics, used for what each pattern means (see the HIG's Playing haptics):
/// alignment when something snaps into line, generic for other confirmations. Each takes
/// the Haptics setting, and plays nothing when it's off.
@MainActor
enum Haptics {
	/// A dragged divider snapped to the middle.
	static func aligned(if enabled: Bool) {
		play(.alignment, if: enabled)
	}

	/// A discrete change took effect: a window marked, the board switched display, marked
	/// windows rotated through a preset's slots.
	static func confirm(if enabled: Bool) {
		play(.generic, if: enabled)
	}

	private static func play(_ pattern: NSHapticFeedbackManager.FeedbackPattern, if enabled: Bool) {
		guard enabled else { return }
		NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
	}
}

extension EnvironmentValues {
	/// The Haptics setting, for views that play them.
	@Entry var hapticsEnabled = true
}
