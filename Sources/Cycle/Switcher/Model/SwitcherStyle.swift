import SwiftUI

/// How the switcher lays out windows.
enum SwitcherStyle: String, CaseIterable {
	/// One group per app, its windows side by side (the default).
	case grouped
	/// Thumbnails in rows, labels below.
	case grid
	/// A list with large app icons, and a big preview of the highlighted window.
	case list

	var title: String { traits.title }
	var shortTitle: String { traits.shortTitle }
	var systemImage: String { traits.systemImage }

	private var traits: (title: String, shortTitle: String, systemImage: String) {
		let traits: (title: String, shortTitle: String, systemImage: String) =
			switch self {
			case .grouped: ("Grouped by App", "By App", "rectangle.3.group")
			case .grid: ("Grid", "Grid", "square.grid.3x2")
			case .list: ("List", "List", "list.bullet.rectangle")
			}
		assert(traits.shortTitle.count <= traits.title.count, "the short title is no longer")
		assert(!traits.systemImage.contains(" "), "a symbol name has no spaces")
		return traits
	}
}
