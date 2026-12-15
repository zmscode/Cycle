import AppKit
import CycleCore

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
	private let handler: () -> Void

	init(_ title: String, systemImage: String? = nil, handler: @escaping () -> Void) {
		self.handler = handler
		// P8 exception: this item MAY be called through a selector, because NSMenuItem calls
		// back only through target–action. The target MUST be the item itself, and `run` MUST
		// take no arguments.
		super.init(title: title, action: #selector(run), keyEquivalent: "")
		target = self
		precondition(!title.isEmpty, "a menu item has a title")
		if let systemImage {
			image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)
			precondition(image != nil, "the symbol exists")
		}
	}

	@available(*, unavailable)
	required init(coder: NSCoder) {
		fatalError("init(coder:) is not used")
	}

	@objc private func run() {
		handler()
	}
}
