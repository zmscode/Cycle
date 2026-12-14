import CoreGraphics
import RiftCore

/// One of Cycle's own presets, as a Rift tree of numbered slots.
package enum BuiltinPreset: String, CaseIterable, Identifiable {
	case halves, thirds, quarters, mainStack, centre, rows, full

	package var id: String { rawValue }

	package var title: String {
		let title =
			switch self {
			case .halves: "Halves"
			case .thirds: "Thirds"
			case .quarters: "Quarters"
			case .mainStack: "Main + Stack"
			case .centre: "Centre"
			case .rows: "Rows"
			case .full: "Full"
			}
		precondition(!title.isEmpty, "every preset is named on the board")
		precondition(title.first?.isUppercase ?? false, "titles are capitalised")
		return title
	}

	/// Shown when settings has never been changed.
	package static let defaultEnabled: [BuiltinPreset] = [
		.halves, .thirds, .quarters, .mainStack, .full,
	]

	/// The slot tree. `mainShare` is the main window's share of the width in Main + Stack
	/// and Centre.
	package func layout(mainShare: Double) -> RiftLayout<Int> {
		let main = min(max(mainShare, 0.3), 0.8)
		let side = (1 - main) / 2
		let layout =
			switch self {
			case .full: RiftLayout<Int>.pane(0)
			case .halves: Self.split(.horizontal, 0.5, .pane(0), .pane(1))
			case .rows: Self.split(.vertical, 0.5, .pane(0), .pane(1))
			case .thirds:
				Self.split(
					.horizontal, 1.0 / 3, .pane(0),
					Self.split(.horizontal, 0.5, .pane(1), .pane(2)))
			case .quarters:
				Self.split(
					.vertical, 0.5,
					Self.split(.horizontal, 0.5, .pane(0), .pane(1)),
					Self.split(.horizontal, 0.5, .pane(2), .pane(3)))
			case .mainStack:
				Self.split(
					.horizontal, main, .pane(0), Self.split(.vertical, 0.5, .pane(1), .pane(2)))
			case .centre:
				Self.split(
					.horizontal, side, .pane(0),
					Self.split(.horizontal, main / (main + side), .pane(1), .pane(2)))
			}
		let numbered = Array(0..<layout.paneIDs.count)
		precondition(layout.paneIDs == numbered, "slots are numbered 0, 1, 2… in order")
		precondition((0.3...0.8).contains(main), "the main window takes 30–80% of the width")
		return layout
	}

	/// Slots in the order existing windows fill them: the main one first.
	package func slotOrder(mainShare: Double) -> [Int] {
		self == .centre ? [1, 0, 2] : layout(mainShare: mainShare).paneIDs
	}

	private static func split(
		_ axis: RiftAxis, _ position: Double, _ first: RiftLayout<Int>, _ second: RiftLayout<Int>
	) -> RiftLayout<Int> {
		.split(RiftSplit(axis: axis, position: position, first: first, second: second))
	}
}
