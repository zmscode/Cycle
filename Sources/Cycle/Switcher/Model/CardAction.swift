import CycleCore
import SwiftUI

/// Actions on a card's window, from its controls or the keyboard. DockDoor's equivalent
/// is its `PreviewAction` enum.
enum CardAction: CaseIterable {
	case quit, close, minimize, fullScreen, hide

	/// The three standard controls, in macOS order. Quit sits after them, apart.
	static let trafficLights: [CardAction] = [.close, .minimize, .fullScreen]

	var title: LocalizedStringKey { LocalizedStringKey(traits.title) }
	var systemImage: String { traits.systemImage }
	var color: Color { traits.color }

	private var traits: (title: String, systemImage: String, color: Color) {
		let traits: (title: String, systemImage: String, color: Color) =
			switch self {
			case .quit: ("Quit App", "power", Theme.Colors.quit)
			case .close: ("Close Window", "xmark", Theme.Colors.close)
			case .minimize: ("Minimize", "minus", Theme.Colors.minimize)
			case .fullScreen:
				("Full Screen", "arrow.up.left.and.arrow.down.right", Theme.Colors.fullScreen)
			case .hide: ("Hide App", "eye.slash", Theme.Colors.hide)
			}
		precondition(!traits.title.isEmpty, "every action is named for VoiceOver")
		precondition(!traits.systemImage.contains(" "), "a symbol name has no spaces")
		return traits
	}
}
