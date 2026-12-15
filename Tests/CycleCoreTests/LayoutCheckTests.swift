import CoreGraphics
import CycleCore
import Foundation
import RiftCore
import Testing

/// Checks layouts from hand-edited files: ones that can't be shown are refused as they're
/// read, instead of crashing when they're used, and no two displays share a split's ID.
@MainActor @Suite struct LayoutCheckTests {
	typealias Tree = RiftLayout<RememberedSlot>
	let one = RememberedSlot.window(RememberedWindow(windowID: 1, bundleID: "com.a", title: "One"))

	func problem(reading tree: Tree) throws -> LayoutFile.DecodeError? {
		let data = try LayoutFile(displays: ["display-a": tree]).encoded()
		do throws(LayoutFile.DecodeError) {
			_ = try LayoutFile.decode(data)
			return nil
		} catch {
			return error
		}
	}

	@Test(arguments: [-5, 64, 100, Int.max])
	func aSlotWithNoPlaceholderIsRefused(slot: Int) throws {
		let found = try problem(reading: evenRow([one, .empty(slot: slot)]))
		#expect(found == .badLayout(.slotOutOfRange(slot)))
	}

	@Test(arguments: [0, 63])
	func theFirstAndLastSlotsAreRead(slot: Int) throws {
		#expect(try problem(reading: evenRow([one, .empty(slot: slot)])) == nil)
	}

	@Test func theSameWindowTwiceIsRefused() throws {
		#expect(try problem(reading: evenRow([one, one])) == .badLayout(.repeatedPane))
	}

	@Test func aSharedSplitIDIsRefused() throws {
		let id = UUID()
		let inner = Tree.split(
			RiftSplit(
				id: id, axis: .vertical, first: .pane(.empty(slot: 0)),
				second: .pane(.empty(slot: 1))))
		let tree = Tree.split(
			RiftSplit(id: id, axis: .horizontal, first: .pane(one), second: inner))
		#expect(try problem(reading: tree) == .badLayout(.repeatedSplit))
	}

	@Test(arguments: [-0.1, 1.5])
	func aSplitOutsideItsAreaIsRefused(position: Double) throws {
		let tree = split(.horizontal, position, .pane(one), .pane(.empty(slot: 0)))
		#expect(try problem(reading: tree) == .badLayout(.badPosition))
	}

	@Test func aBadWorkspaceIsLeftOutAndReported() throws {
		var config = CycleConfig()
		config.tiling.workspaces = [
			Workspace(name: "Bad", displays: ["d": .pane(.empty(slot: 99))]),
			Workspace(name: "Nowhere", displays: [:]),
			Workspace(name: "Twice", displays: ["d": .pane(one), "e": .pane(one)]),
			Workspace(name: "Good", displays: ["d": .pane(one)]),
		]
		let read = try CycleConfig.decode(try JSONEncoder().encode(config))
		#expect(read.config.tiling.workspaces.map(\.name) == ["Good"])
		#expect(read.issues.count == 3)
		#expect(read.issues.first?.hasPrefix("tiling.workspaces.0:") == true)
	}

	@Test func aBadPresetIsLeftOutAndReported() throws {
		var config = CycleConfig()
		config.tiling.customPresets = [
			CustomPreset(id: "custom-good", name: "Good", layout: evenRow([0, 1])),
			CustomPreset(id: "custom-bad", name: "Bad", layout: evenRow([0, 0])),
		]
		let read = try CycleConfig.decode(try JSONEncoder().encode(config))
		#expect(read.config.tiling.customPresets.map(\.name) == ["Good"])
		#expect(read.issues.first?.hasPrefix("tiling.customPresets.1:") == true)
	}

	@Test func namesAndIDsAreMadeUsable() throws {
		var config = CycleConfig()
		let layout = evenRow([0, 1])
		config.tiling.customPresets = [
			CustomPreset(id: "custom-a", name: "Two\nLines", layout: layout),
			CustomPreset(id: "custom-a", name: "Again", layout: layout),
			CustomPreset(id: "halves", name: " ", layout: layout),
			CustomPreset(id: "", name: "", layout: layout),
		]
		let workspace = Workspace(name: "\r\n", displays: ["d": .pane(one)])
		config.tiling.workspaces = [workspace, workspace]
		let read = try CycleConfig.decode(try JSONEncoder().encode(config))
		let presets = read.config.tiling.customPresets
		#expect(presets.map(\.name) == ["Two Lines", "Again", "Custom", "Custom"])
		#expect(presets.first?.id == "custom-a")
		let ids = Set(presets.map(\.id))
		#expect(ids.count == 4 && !ids.contains("") && !ids.contains("halves"))
		let workspaces = read.config.tiling.workspaces
		#expect(workspaces.map(\.name) == ["Workspace", "Workspace"])
		#expect(Set(workspaces.map(\.id)).count == 2)
		#expect(read.issues.isEmpty)
	}

	@Test func displaysLaidOutAlikeHaveTheirOwnSplitIDs() throws {
		let layout: RiftLayout<CGWindowID> = evenRow([
			TilingSlot.placeholder(0), TilingSlot.placeholder(1),
		])
		let store = TilingStore(remembered: [:], fillsGaps: true)
		_ = store.save(layout, for: "a", windows: [])
		_ = store.save(layout, for: "b", windows: [])
		let first = try #require(store.tree(for: "a"))
		let second = try #require(store.tree(for: "b"))
		#expect(Set(first.splitIDs).isDisjoint(with: second.splitIDs))
		#expect(first.paneIDs == second.paneIDs)
		// The same display keeps its own: a grip being dragged must not change ID.
		_ = store.save(layout, for: "a", windows: [])
		#expect(store.tree(for: "a")?.splitIDs == first.splitIDs)

		let loaded = TilingStore(remembered: ["a": first, "b": first], fillsGaps: true)
		let ids = ["a", "b"].flatMap { loaded.tree(for: $0)?.splitIDs ?? [] }
		#expect(Set(ids).count == 2)
	}

	@Test func aWindowOnTwoDisplaysStaysOnTheFirst() throws {
		let tree: Tree = evenRow([one, .empty(slot: 0)])
		let store = TilingStore(remembered: ["a": tree, "b": tree], fillsGaps: true)
		#expect(store.hasAwayWindows)
		#expect(store.tree(for: "b")?.paneIDs == [.empty(slot: 0)])
		_ = store.bind([window(1, bundleID: "com.a", title: "One")])
		#expect(!store.hasAwayWindows)
		_ = store.layout(for: "a")
		_ = store.layout(for: "b")
		_ = store.windowClosed(1)
		_ = store.appQuit(100)
		#expect(store.display(of: 1) == nil)
	}
}
