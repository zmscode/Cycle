import CycleCore

#if DEBUG
	import AppKit
	import RiftCore
	import SwiftUI

	/// `Cycle --render-board <folder>` (debug builds): renders the tiling board offscreen for
	/// scripted drags, one PNG per pointer position, so the board can be checked without
	/// dragging anything on screen.
	@MainActor
	enum BoardRenderHarness {
		private static let frame = CGRect(x: 0, y: 0, width: 1504, height: 846)
		private static let visible = CGRect(x: 0, y: 70, width: 1504, height: 746)
		private static let switcher = CGRect(x: 302, y: 340, width: 900, height: 180)

		/// The fixture every board render shares: four windows, the halves layout and the board.
		private struct Scene {
			let state: SwitcherState
			let halves: RiftLayout<CGWindowID>
			let placement: BoardPlacement
			let board: TilingBoard
		}

		static func run(into folder: URL) throws {
			precondition(folder.isFileURL, "frames are written to a folder on disk")
			try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
			// Its own settings, in a scratch folder: renders never read or write the user's
			// `cycle.config`, so they come out the same on any Mac.
			let configFolder = FileManager.default.temporaryDirectory
				.appending(path: "cycle-render-\(UUID().uuidString)", directoryHint: .isDirectory)
			// An empty config is all defaults; with no file the store would read old UserDefaults.
			try FileManager.default.createDirectory(
				at: configFolder, withIntermediateDirectories: true)
			try Data("{}".utf8).write(to: configFolder.appending(path: "cycle.config"))
			let settings = Settings(store: ConfigStore(directory: configFolder))
			defer { removeScratch(configFolder) }
			let scene = makeScene(settings)
			var log: [String] = []
			try renderDrags(scene, into: folder, log: &log)
			try renderBoardOnly(scene, into: folder)
			try renderEditor(currentLayout: scene.halves, into: folder)
			log += rowRemovals()
			try renderSwitchers(into: folder, settings: settings)
			try log.joined(separator: "\n").write(
				to: folder.appending(path: "log.txt"), atomically: true, encoding: .utf8)
			precondition(!log.isEmpty, "every run renders drags")
			print("rendered \(log.count) frames to \(folder.path)")
		}

		/// Deletes the scratch config folder, reporting (not throwing) a failure.
		private static func removeScratch(_ folder: URL) {
			do {
				try FileManager.default.removeItem(at: folder)
			} catch {
				FileHandle.standardError.write(Data("render-board: \(error)\n".utf8))
			}
		}

		private static func makeScene(_ settings: Settings) -> Scene {
			let windows = [
				window(1, "Helium", CGRect(x: 0, y: 30, width: 747, height: 746)),
				window(2, "Zed", CGRect(x: 757, y: 30, width: 747, height: 746)),
				window(3, "TextEdit", CGRect(x: 300, y: 200, width: 600, height: 400)),
				window(4, "Notes", CGRect(x: 400, y: 250, width: 500, height: 400)),
			]
			let colors: [CGWindowID: NSColor] = [
				1: .systemTeal, 2: .systemPurple, 3: .systemOrange, 4: .systemGreen,
			]
			let state = SwitcherState()
			state.windows = windows
			state.recentOrder = windows
			for window in windows {
				state.images[window.id] = image(window.appName, colors[window.id] ?? .gray)
			}
			let halves: RiftLayout<CGWindowID> = .split(
				RiftSplit(axis: .horizontal, position: 0.5, first: .pane(1), second: .pane(2)))
			let saved = settings.tilingPresets
			let presets = saved.isEmpty ? [.builtin(.halves)] : saved
			let placement = TilingOverlayPanel.placement(
				frame: frame, visible: visible, switcher: switcher, presets: presets)
			let board = TilingBoard(
				layout: halves,
				visible: CGRect(
					x: visible.minX, y: frame.maxY - visible.maxY, width: visible.width,
					height: visible.height),
				placement: placement, displayScale: 2, options: settings.tilingOptions)
			precondition(state.windows.count == colors.count, "every window has a color")
			precondition(board.layout?.paneIDs.count == 2, "the board starts as halves")
			return Scene(state: state, halves: halves, placement: placement, board: board)
		}

		/// One drag frame: the board with `ids` picked up and the pointer at `point`.
		private static func renderDrag(
			_ scene: Scene, named name: String, dragging ids: [CGWindowID], at point: CGPoint,
			into folder: URL
		) throws -> String {
			precondition(!ids.isEmpty, "a drag picks up at least one window")
			precondition(!name.isEmpty, "each frame needs a file name")
			guard let screen = NSScreen.main else { throw HarnessError.noScreen }
			var drag = WindowDrag(
				windowID: ids[0], windowIDs: ids, screen: screen, board: scene.board,
				pointer: point, target: nil)
			drag.target = scene.board.target(at: point, dragging: ids)
			scene.state.drag = drag
			let crop = scene.placement.card.insetBy(dx: -90, dy: -90)
			let view = TilingOverlayView(state: scene.state)
				.frame(width: frame.width, height: frame.height)
				.background(Color(white: 0.12))
			try write(view, crop: crop, to: folder.appending(path: "\(name).png"))
			let preview = drag.preview.map { String(describing: $0.paneIDs) } ?? "none"
			return "\(name)\t\(String(describing: drag.target))\tpreview: \(preview)"
		}

		/// Sweeps across the board, dragging an untiled window, a tiled one and a group.
		private static func renderDrags(
			_ scene: Scene, into folder: URL, log: inout [String]
		) throws {
			let before = log.count
			precondition(!scene.placement.chips.isEmpty, "the board shows at least one preset")
			let b = scene.placement.screen
			func render(_ name: String, _ ids: [CGWindowID], _ point: CGPoint) throws {
				precondition(!ids.isEmpty, "a drag picks up a window")
				precondition(
					scene.placement.card.contains(point), "the pointer stays over the card")
				log.append(
					try renderDrag(scene, named: name, dragging: ids, at: point, into: folder))
			}
			for step in 0...10 {
				let x = b.minX + 4 + (b.width - 8) * CGFloat(step) / 10
				let point = CGPoint(x: x, y: b.midY)
				try render("a-untiled-x" + twoDigits(step), [3], point)
				try render("b-tiled-x" + twoDigits(step), [1], point)
			}
			for step in 0...6 {
				let y = b.minY + 4 + (b.height - 8) * CGFloat(step) / 6
				let point = CGPoint(x: b.midX + b.width / 4, y: y)
				try render("c-untiled-y" + twoDigits(step), [3], point)
			}
			try render("d-group-center", [3, 4], CGPoint(x: b.minX + b.width * 0.75, y: b.midY))
			// Marked windows fill slots left to right by mark, whichever slot is hovered.
			if let halves = scene.placement.chips.first {
				let point = CGPoint(x: halves.rect.maxX - 4, y: halves.rect.midY)
				try render("e-halves-right-slot", [3, 4], point)
			}
			for chip in scene.placement.chips {
				let point = CGPoint(x: chip.rect.minX + 4, y: chip.rect.minY + 4)
				try render("e-chip-\(chip.preset.id)", [3, 4], point)
			}
			precondition(log.count > before, "the sweeps render frames")
		}

		/// The board on its own (a session on a tiled screen, nothing picked up).
		private static func renderBoardOnly(_ scene: Scene, into folder: URL) throws {
			precondition(scene.state.drag != nil, "the drags ran first")
			scene.state.drag = nil
			scene.state.board = scene.board
			precondition(scene.state.board != nil, "the board is shown")
			let crop = scene.placement.card.insetBy(dx: -20, dy: -20)
			let view = TilingOverlayView(state: scene.state)
				.frame(width: frame.width, height: frame.height)
				.background(Color(white: 0.12))
			try write(view, crop: crop, to: folder.appending(path: "f-board-only.png"))
		}

		/// The preset editor, part way through making a preset.
		private static func renderEditor(
			currentLayout: RiftLayout<CGWindowID>, into folder: URL
		) throws {
			var draft = PresetDraft(
				startingWith: BuiltinPreset.mainStack.layout(mainShare: 0.6), name: "Coding")
			let panes = draft.layout.paneIDs.count
			if let stack = draft.layout.paneIDs.last { draft.split(stack, along: .horizontal) }
			precondition(panes > 1, "main and stack are two panes")
			precondition(draft.layout.paneIDs.count == panes + 1, "the split adds a pane")
			let editor = PresetEditor(
				draft: .constant(draft), currentLayout: currentLayout.mapPanes { Int($0) },
				mainShare: 0.6, onSave: {}, onCancel: {}, onDelete: {}, onEditingText: { _ in }
			)
			.padding(10)
			.frame(width: 276)
			.background(Color(white: 0.16))
			.environment(\.colorScheme, .dark)
			try write(editor, crop: nil, to: folder.appending(path: "g-editor.png"))
		}

		/// Rows close up in proportion: the widths left after removing pane 2.
		private static func rowRemovals() -> [String] {
			let thirds = BuiltinPreset.thirds.layout(mainShare: 0.6)
				.mapPanes { CGWindowID($0 + 1) }
			let rest: RiftLayout<CGWindowID> = .split(
				RiftSplit(axis: .horizontal, position: 0.5, first: .pane(2), second: .pane(3)))
			let uneven: RiftLayout<CGWindowID> = .split(
				RiftSplit(axis: .horizontal, position: 0.6, first: .pane(1), second: rest))
			let metrics = RiftMetrics(dividerThickness: 0, minimumPaneSize: .zero)
			let lines = [("thirds", thirds), ("60-20-20", uneven)].map { name, tree in
				let frames =
					tree.removingProportionally(2)?.geometry(
						in: CGRect(x: 0, y: 0, width: 1200, height: 100), metrics: metrics
					).paneFrames ?? [:]
				let widths = frames.sorted { $0.key < $1.key }
					.map { "\($0.key)=\(Int($0.value.width))" }
				return "remove 2 from \(name): " + widths.joined(separator: " ")
			}
			precondition(thirds.paneIDs.count == 3, "thirds has three panes")
			precondition(lines.count == 2, "one line per tree")
			return lines
		}

		private enum HarnessError: Error {
			case noScreen
			case noImage(URL)
			case noPNG(URL)
		}

		/// The switcher with previews off, grid and grouped, using real apps' icons.
		private static func renderSwitchers(into folder: URL, settings: Settings) throws {
			let ids = [
				"com.apple.finder", "com.apple.Safari", "com.apple.Terminal", "com.apple.Notes",
			]
			let apps = ids.compactMap {
				NSRunningApplication.runningApplications(withBundleIdentifier: $0).first
			}
			let running = apps.isEmpty ? [NSRunningApplication.current] : apps
			precondition(!running.isEmpty, "Cycle itself is always running")
			var windows: [SwitcherWindow] = []
			for (index, app) in running.enumerated() {
				for n in 0..<(index == 0 ? 2 : 1) {
					windows.append(
						SwitcherWindow(
							id: CGWindowID(100 + windows.count), pid: app.processIdentifier,
							appName: app.localizedName ?? "App", bundleID: app.bundleIdentifier,
							title: n == 0 ? "Project notes — draft" : "Downloads",
							bounds: CGRect(x: 0, y: 0, width: 900, height: 600), axElement: nil,
							isMinimized: index == 2, isAppHidden: false, isOnOtherSpace: false,
							isWindowless: false))
				}
			}
			settings.showPreviews = false
			precondition(windows.count > 1, "the first app has two windows")
			let permissions = Permissions(settings: settings)
			let controller = SwitcherController(
				settings: settings, permissions: permissions,
				permissionsWindow: PermissionsWindow(permissions: permissions))
			controller.state.windows = windows
			controller.state.allWindows = windows
			controller.state.recentOrder = windows
			controller.state.selectedID = windows[1].id
			controller.state.markedIDs = windows.count > 2 ? [windows[2].id] : []
			for style in [SwitcherStyle.grid, .grouped] {
				let ordered = style == .grouped ? SwitcherGroup.groupedOrder(windows) : windows
				controller.state.windows = ordered
				let metrics = SwitcherLayout.metrics(
					for: ordered, style: style, maxSize: CGSize(width: 1200, height: 700),
					showsSearchBar: false, showsPreviews: settings.showPreviews)
				// ImageRenderer doesn't draw scroll views, so the cards are laid out directly.
				let view = SwitcherCardsPreview(
					state: controller.state, controller: controller, metrics: metrics
				)
				.frame(width: metrics.bodySize.width, height: metrics.bodySize.height)
				.glassSheet()
				.padding(40)
				.background(Color(white: 0.35))
				try write(view, crop: nil, to: folder.appending(path: "h-no-previews-\(style).png"))
			}
			precondition(
				controller.state.windows.count == windows.count, "grouping keeps every window")
		}

		private static func write<V: View>(_ view: V, crop: CGRect?, to url: URL) throws {
			let renderer = ImageRenderer(content: view)
			renderer.scale = 2
			guard var cg = renderer.cgImage else { throw HarnessError.noImage(url) }
			precondition(cg.width > 0, "a rendered view has pixels")
			if let crop,
				let cropped = cg.cropping(
					to: CGRect(
						x: crop.minX * 2, y: crop.minY * 2, width: crop.width * 2,
						height: crop.height * 2))
			{
				cg = cropped
			}
			let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
			guard let png else { throw HarnessError.noPNG(url) }
			precondition(!png.isEmpty, "a PNG has a header")
			try png.write(to: url)
		}

		private static func window(_ id: CGWindowID, _ name: String, _ bounds: CGRect)
			-> SwitcherWindow
		{
			precondition(id != 0, "window 0 means no window")
			precondition(!bounds.isEmpty, "a test window has a size")
			return SwitcherWindow(
				id: id, pid: 0, appName: name, bundleID: "test.\(name)", title: name,
				bounds: bounds, axElement: nil, isMinimized: false, isAppHidden: false,
				isOnOtherSpace: false, isWindowless: false)
		}

		private static func image(_ text: String, _ color: NSColor) -> NSImage {
			precondition(!text.isEmpty, "the label names the window")
			let image = NSImage(size: CGSize(width: 800, height: 600), flipped: false) { rect in
				color.setFill()
				rect.fill()
				let attributes: [NSAttributedString.Key: Any] = [
					.font: NSFont.boldSystemFont(ofSize: 120), .foregroundColor: NSColor.white,
				]
				(text as NSString).draw(at: CGPoint(x: 40, y: 220), withAttributes: attributes)
				return true
			}
			precondition(image.size.width > 0, "the placeholder has a size")
			return image
		}
	}
#endif

/// `n` as two digits, so frames sort by name.
private func twoDigits(_ n: Int) -> String {
	precondition((0...99).contains(n), "a step fits two digits")
	return n < 10 ? "0\(n)" : "\(n)"
}
