import CoreGraphics

/// The held modifier that opens the switcher — DockDoor's `KeyboardInitializerModifier`
/// (option / control / command / shift). The trailing key is Tab.
package enum InitializerModifier: String, CaseIterable {
	case command, option, control

	package var flag: CGEventFlags { traits.flag }
	/// "Command", "Option" or "Control".
	package var name: String { rawValue.capitalized }
	package var symbol: String { traits.symbol }

	private var traits: (flag: CGEventFlags, symbol: String) {
		let traits: (flag: CGEventFlags, symbol: String) =
			switch self {
			case .command: (.maskCommand, "⌘")
			case .option: (.maskAlternate, "⌥")
			case .control: (.maskControl, "⌃")
			}
		precondition(traits.symbol.count == 1, "a symbol is one character")
		precondition(
			!traits.flag.contains(.maskShift), "Shift reverses the switcher; it can't open it")
		return traits
	}
}
