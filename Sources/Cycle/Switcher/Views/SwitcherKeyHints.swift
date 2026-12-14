import CycleCore
import SwiftUI

/// The switcher's main keys, as keycaps with labels.
struct SwitcherKeyHints: View {
	/// The modifier held with Tab, shown with the tiling keys.
	let modifier: InitializerModifier

	var body: some View {
		HStack(spacing: 14) {
			KeyHint(key: "⇥", label: "Next")
			KeyHint(key: "↑↓", label: "Move")
			KeyHint(key: "␣", label: "Mark")
			KeyHint(key: "\(modifier.symbol)1–9", label: "Tile")
			KeyHint(key: "⎋", label: "Cancel")
			Text("Type to filter")
		}
		.font(.caption)
		.foregroundStyle(.secondary)
	}
}
