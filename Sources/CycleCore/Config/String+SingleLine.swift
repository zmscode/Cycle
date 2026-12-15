import Foundation

extension String {
	/// The text on one line, with no space around it. Names come from hand-edited files, text
	/// fields and other apps, and are shown and read out as a line.
	package var singleLine: String {
		split(whereSeparator: \.isNewline).joined(separator: " ")
			.trimmingCharacters(in: .whitespaces)
	}
}
