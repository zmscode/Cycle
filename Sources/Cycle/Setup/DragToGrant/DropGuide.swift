import AppKit
import CycleCore
import SwiftUI

/// While the icon is being dragged: dims every screen except the System Settings window,
/// rims that window, and captions it (Rex's `DropGuide` + `SpotlightPanel`). The panels
/// ignore the mouse, so the drop lands on Settings underneath.
@MainActor
final class DropGuide {
	private var panels: [NSPanel] = []
	/// The last guide fading out. Its panels are never shown again, so it's left to finish.
	private var fadeOut: Task<Void, Never>?

	func show(target: SystemSettingsWindow) {
		precondition(!target.frame.isEmpty, "the guide frames a window")
		hide()
		for screen in NSScreen.screens {
			let panel = NSPanel(
				contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
				backing: .buffered, defer: false)
			panel.level = .floating
			panel.isOpaque = false
			panel.backgroundColor = .clear
			panel.hasShadow = false
			panel.ignoresMouseEvents = true
			panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
			let hole = target.frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
			let showsCaption = screen.frame.intersects(target.frame)
			panel.contentView = NSHostingView(
				rootView: SpotlightView(
					hole: hole, size: screen.frame.size, showsCaption: showsCaption))
			panel.alphaValue = 0
			panel.orderFrontRegardless()
			NSAnimationContext.runAnimationGroup {
				$0.duration = 0.18
				panel.animator().alphaValue = 1
			}
			panels.append(panel)
		}
		precondition(panels.allSatisfy(\.ignoresMouseEvents), "the drop lands on Settings beneath")
	}

	func hide() {
		let old = panels
		precondition(old.allSatisfy(\.ignoresMouseEvents), "the guide never takes the drop")
		panels = []
		guard !old.isEmpty else { return }
		fadeOut = Task { @MainActor in
			await NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.18
				for panel in old { panel.animator().alphaValue = 0 }
			}
			for panel in old { panel.orderOut(nil) }
		}
	}
}
