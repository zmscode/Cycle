import AppKit
import CycleCore
import RiftCore
import SwiftUI

/// Cycle's settings, as a floating sheet of glass tiles. During a switcher session it
/// opens under the switcher's gear and edits apply to the open switcher at once; when
/// Cycle is reopened from Finder or Spotlight it opens by itself in the middle of the
/// screen. There's no menu-bar item.
@MainActor
protocol SettingsPanelHost: AnyObject {
	/// Whether ⌘Tab reaches Cycle, for the permissions tile.
	var tapIsRunning: Bool { get }
	/// The screen's tiled layout as preset slots, for the editor's "This Screen".
	func currentPresetLayout() -> RiftLayout<Int>?
	/// The current layouts as a workspace named `name`.
	func captureWorkspace(named name: String) -> Workspace?
	/// Applies `workspace`; returns how many of its displays were skipped.
	func applyWorkspaceFromSettings(_ workspace: Workspace) -> Int
}

@MainActor
final class SettingsPanelController {
	let settings: MenuSettings
	private let permissions: Permissions
	private let permissionsWindow: PermissionsWindow
	private let sizing = SettingsPanelSizing()
	private weak var host: (any SettingsPanelHost)?
	private var panel: NSPanel?
	/// Set for the standalone panel, which closes on a click elsewhere or Escape. In a
	/// session the switcher handles both.
	private var clickMonitor: Any?
	private var keyMonitor: Any?
	/// The panel fading out; showing it again calls that off.
	private var fadeOut: Task<Void, Never>?

	var isVisible: Bool { panel?.isVisible == true }

	/// The panel's frame on screen while it's open.
	var frame: CGRect? { isVisible ? panel?.frame : nil }

	/// The panel's size at its content's natural height.
	var size: CGSize { preparedPanel().frame.size }

	/// The panel's size when it may be at most `maxHeight` tall (it scrolls past that).
	func prepare(maxHeight: CGFloat) -> CGSize {
		sizing.maxHeight = maxHeight
		return preparedPanel().frame.size
	}

	init(
		host: any SettingsPanelHost, settings: Settings, permissions: Permissions,
		permissionsWindow: PermissionsWindow
	) {
		self.host = host
		self.settings = MenuSettings(settings: settings)
		self.permissions = permissions
		self.permissionsWindow = permissionsWindow
	}

	/// Opens with its top-left corner at `topLeft` (screen coordinates), beside the switcher.
	func show(topLeft: CGPoint) {
		// Never past the bottom of the screen: the tiles scroll instead.
		let visible =
			(NSScreen.screens.first { $0.frame.contains(topLeft) } ?? NSScreen.main)?
			.visibleFrame ?? .zero
		sizing.maxHeight = min(sizing.maxHeight, topLeft.y - visible.minY - Self.screenMargin)
		precondition(topLeft.x.isFinite, "the anchor is a point on screen")
		let panel = preparedPanel()
		panel.setFrameTopLeftPoint(topLeft)
		fadeIn(panel)
		precondition(panel.isVisible, "the panel is on screen")
	}

	/// Opens by itself, centred on the screen under the pointer, or comes forward if it's
	/// already open that way.
	func showStandalone() {
		if clickMonitor != nil, let panel, panel.isVisible {
			NSApp.activate()
			return panel.makeKeyAndOrderFront(nil)
		}
		let visible = SwitcherPanel.screenUnderPointer().visibleFrame
		sizing.maxHeight = visible.height - Self.screenMargin * 4
		precondition(sizing.maxHeight < visible.height, "the panel leaves a margin")
		#if DEBUG
			// For checking the scrolling layout on a big screen.
			if let cap = ProcessInfo.processInfo.environment["CYCLE_SETTINGS_MAX_HEIGHT"]
				.flatMap(Double.init)
			{
				sizing.maxHeight = cap
			}
		#endif
		let panel = preparedPanel()
		panel.setFrameOrigin(
			CGPoint(
				x: visible.midX - panel.frame.width / 2,
				y: visible.midY - panel.frame.height / 2))
		precondition(visible.contains(CGPoint(x: panel.frame.midX, y: panel.frame.midY)), "centred")
		NSApp.activate()
		fadeIn(panel)
		panel.makeKey()
		precondition(clickMonitor == nil, "the standalone panel is opened once")
		clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
			.leftMouseDown, .rightMouseDown,
		]) {
			[weak self] _ in
			MainActor.assumeIsolated { self?.close() }
		}
		keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
			guard event.keyCode == Key.escape else { return event }
			MainActor.assumeIsolated { self?.close() }
			return nil
		}
	}

	func close() {
		if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
		if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
		clickMonitor = nil
		keyMonitor = nil
		precondition(clickMonitor == nil, "a closed panel watches no clicks")
		guard let panel, panel.isVisible else { return }
		precondition(panel.contentView != nil, "the panel was made with its view")
		fadeOut?.cancel()
		fadeOut = Task { @MainActor in
			await NSAnimationContext.runAnimationGroup { context in
				context.duration = 0.1
				panel.animator().alphaValue = 0
			}
			guard !Task.isCancelled else { return }
			panel.orderOut(nil)
		}
	}

	/// Space kept between the panel and the screen's edge.
	private static let screenMargin: CGFloat = 12

	private func preparedPanel() -> NSPanel {
		permissions.refresh()
		let panel = self.panel ?? makePanel()
		self.panel = panel
		if let host = panel.contentView { panel.setContentSize(host.fittingSize) }
		precondition(self.panel === panel, "the panel is made once and kept")
		precondition(panel.contentView != nil, "the panel shows the settings view")
		return panel
	}

	/// Fits the panel to its content, keeping its top edge where it is.
	private func fitToContent() {
		guard let panel, let host = panel.contentView else { return }
		let top = panel.frame.maxY
		let size = host.fittingSize
		precondition(size.height >= 0, "a fitting size is never negative")
		let frame = CGRect(
			x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height)
		panel.setFrame(frame, display: true, animate: false)
		precondition(panel.frame.maxY == top, "the top edge stays put")
	}

	private func fadeIn(_ panel: NSPanel) {
		fadeOut?.cancel()
		fadeOut = nil
		panel.alphaValue = 0
		panel.orderFrontRegardless()
		precondition(panel.isVisible, "the panel is ordered in before it fades")
		NSAnimationContext.runAnimationGroup {
			$0.duration = 0.12
			panel.animator().alphaValue = 1
		}
	}

	private func makePanel() -> NSPanel {
		let panel = KeyablePanel(
			contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
			backing: .buffered, defer: false)
		// Above the switcher panel, which sits at pop-up menu level.
		panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
		panel.isOpaque = false
		panel.backgroundColor = .clear
		// The glass draws its own edge; a window shadow would show square corners.
		panel.hasShadow = false
		panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
		let view = SettingsPanelView(
			settings: settings,
			permissions: permissions,
			tapIsRunning: { [weak self] in self?.host?.tapIsRunning ?? false },
			onSetup: { [weak self] in self?.showSetup() },
			onOpenConfig: { [settings] in settings.settings.store.openInEditor() },
			currentLayout: { [weak self] in self?.host?.currentPresetLayout() },
			captureWorkspace: { [weak self] name in self?.host?.captureWorkspace(named: name) },
			applyWorkspace: { [weak self] workspace in
				self?.host?.applyWorkspaceFromSettings(workspace) ?? 0
			},
			onResize: { [weak self] in self?.fitToContent() },
			onQuit: { NSApp.terminate(nil) },
			sizing: sizing)
		let host = NSHostingView(rootView: view)
		host.sizingOptions = [.intrinsicContentSize]
		panel.contentView = host
		panel.setContentSize(host.fittingSize)
		precondition(panel.level > .popUpMenu, "settings sit above the switcher")
		precondition(panel.contentView === host, "the panel shows the settings view")
		return panel
	}

	private func showSetup() {
		close()
		permissionsWindow.show()
	}
}
