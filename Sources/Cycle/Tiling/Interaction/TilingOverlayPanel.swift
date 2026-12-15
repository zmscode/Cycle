import AppKit
import CycleCore
import SwiftUI

/// A click-through window over the switcher's screen while a window is dragged: it shows
/// the tiling board under the switcher and the dragged window following the pointer. It
/// ignores the mouse, so the drag stays with the switcher panel, where it began.
/// Hears when the overlay's animations finish.
@MainActor
protocol TilingOverlayDelegate: AnyObject {
	/// The windows dropped with `serial` where they couldn't land have faded out.
	func evaporationFinished(serial: Int)
}

@MainActor
final class TilingOverlayPanel {
	weak var delegate: (any TilingOverlayDelegate)?
	private let state: SwitcherState
	private var panel: NSPanel?
	/// The screen the overlay covers, in AppKit coordinates.
	private var screenFrame: CGRect = .zero
	private var screenVisible: CGRect = .zero

	init(state: SwitcherState) {
		self.state = state
	}

	/// Covers `screen` and returns where the board and its preset chips go, in overlay
	/// coordinates: under the switcher, else above it, else along the bottom of the screen.
	func show(on screen: NSScreen, below switcher: CGRect, presets: [TilingPreset])
		-> BoardPlacement
	{
		screenFrame = screen.frame
		screenVisible = screen.visibleFrame
		let panel = self.panel ?? makePanel()
		self.panel = panel
		panel.setFrame(screen.frame, display: false)
		precondition(panel.ignoresMouseEvents, "the drag stays with the switcher panel")
		panel.orderFrontRegardless()
		precondition(screenFrame == screen.frame, "the overlay covers the switcher's screen")
		return placement(picturing: screen, below: switcher, presets: presets)
	}

	/// Where the board goes on the overlay's screen when it pictures `pictured` (another
	/// display, mid-drag): the card takes that display's shape.
	func placement(picturing pictured: NSScreen, below switcher: CGRect, presets: [TilingPreset])
		-> BoardPlacement
	{
		var placement = BoardPlacement.below(
			switcher: switcher, frame: screenFrame, visible: screenVisible,
			pictured: pictured.visibleFrame, presets: presets)
		precondition(screenFrame.width > 0, "the overlay covers a screen")
		placement.displays = Self.displayChips(in: placement)
		precondition(placement.displays.count <= NSScreen.screens.count, "one chip per display")
		return placement
	}

	/// The displays, right-aligned in the board's header, each shaped like its screen.
	private static func displayChips(in placement: BoardPlacement) -> [DisplayChip] {
		let screens = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
		guard screens.count > 1 else { return [] }
		let height = Theme.Tiling.displayChipHeight
		let spacing = Theme.Tiling.chipSpacing / 2
		let y =
			placement.card.minY + Theme.Tiling.boardPadding
			+ (Theme.Tiling.boardHeaderHeight - height) / 2 - 2
		var x = placement.screen.maxX
		var chips: [DisplayChip] = []
		for (index, screen) in screens.enumerated().reversed() {
			guard let display = screen.displayUUID else { continue }
			let width = height * screen.frame.width / max(screen.frame.height, 1)
			x -= width
			chips.insert(
				DisplayChip(
					display: display, number: index + 1,
					rect: CGRect(x: x, y: y, width: width, height: height)), at: 0)
			x -= spacing
		}
		precondition(chips.count <= screens.count, "at most one chip per display")
		let ordered = zip(chips, chips.dropFirst()).allSatisfy { $0.rect.maxX <= $1.rect.minX }
		precondition(ordered, "the chips run left to right, like the displays")
		return chips
	}

	func hide() {
		panel?.orderOut(nil)
	}

	/// A window-server point (top-left of the main screen, y down) in the overlay's
	/// coordinates.
	func local(windowServer point: CGPoint) -> CGPoint {
		let height = NSScreen.screens.first?.frame.height ?? 0
		return local(CGPoint(x: point.x, y: height - point.y))
	}

	/// A rectangle in the overlay's coordinates on the screen (AppKit coordinates).
	func global(_ rect: CGRect) -> CGRect {
		CGRect(
			x: screenFrame.minX + rect.minX, y: screenFrame.maxY - rect.maxY, width: rect.width,
			height: rect.height)
	}

	/// A screen point (AppKit, bottom-left origin) in the overlay's coordinates.
	func local(_ point: CGPoint) -> CGPoint {
		CGPoint(x: point.x - screenFrame.minX, y: screenFrame.maxY - point.y)
	}

	private func makePanel() -> NSPanel {
		let panel = NSPanel(
			contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
			backing: .buffered, defer: false)
		// Above the switcher and its gear.
		panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
		panel.collectionBehavior = [
			.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle,
		]
		panel.isOpaque = false
		panel.backgroundColor = .clear
		panel.hasShadow = false
		panel.ignoresMouseEvents = true
		panel.animationBehavior = .none
		let host = NSHostingView(
			rootView: TilingOverlayView(state: state) { [weak self] serial in
				self?.delegate?.evaporationFinished(serial: serial)
			})
		host.sizingOptions = []
		panel.contentView = host
		precondition(panel.ignoresMouseEvents, "the overlay is click-through")
		precondition(panel.level > .popUpMenu, "the overlay is above the switcher")
		return panel
	}
}
