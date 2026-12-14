import AppKit
import CycleCore
import RiftCore

/// Hears drags and double-clicks on any of a set's grips.
@MainActor
protocol DividerHandlesDelegate: AnyObject {
	func dividerBegan(_ item: DividerHandleItem, at pointer: CGPoint)
	func dividerMoved(to pointer: CGPoint)
	func dividerEnded()
	func dividerReset(_ item: DividerHandleItem)
}

/// A set of divider grips, one window each, kept in step with a list of items: grips are
/// reused by split, moved, and closed when their split goes.
@MainActor
final class DividerHandles {
	weak var delegate: (any DividerHandlesDelegate)?

	private let style: DividerHandleStyle
	private var panels: [UUID: DividerHandlePanel] = [:]
	private var items: [UUID: DividerHandleItem] = [:]

	init(style: DividerHandleStyle) {
		self.style = style
	}

	/// Shows exactly `newItems` (for `display`, or every display when nil), hiding the rest.
	func show(_ newItems: [DividerHandleItem], replacing display: String? = nil) {
		let keep = Set(newItems.map(\.splitID))
		for (id, item) in items
		where !keep.contains(id) && (display == nil || item.display == display) {
			panels[id]?.orderOut(nil)
			panels[id] = nil
			items[id] = nil
		}
		precondition(keep.count == newItems.count, "each split has one grip")
		for item in newItems {
			let panel = panels[item.splitID] ?? makePanel()
			panels[item.splitID] = panel
			items[item.splitID] = item
			panel.handle.axis = item.axis
			panel.setFrame(item.frame.integral, display: true)
			if let above = item.above {
				panel.order(.above, relativeTo: Int(above))
			} else {
				panel.orderFrontRegardless()
			}
		}
		precondition(panels.count == items.count, "every grip has its item")
	}

	func hideAll() {
		show([])
	}

	private func makePanel() -> DividerHandlePanel {
		let panel = DividerHandlePanel(style: style)
		panel.handle.owner = self
		return panel
	}

	private func item(for grip: DividerHandleView) -> DividerHandleItem? {
		panels.first { $0.value.handle === grip }.flatMap { items[$0.key] }
	}
}

extension DividerHandles: DividerGripOwner {
	func gripBegan(_ grip: DividerHandleView, at pointer: CGPoint) {
		guard let item = item(for: grip) else { return }
		delegate?.dividerBegan(item, at: pointer)
	}

	func gripMoved(to pointer: CGPoint) { delegate?.dividerMoved(to: pointer) }

	func gripEnded() { delegate?.dividerEnded() }

	func gripReset(_ grip: DividerHandleView) {
		guard let item = item(for: grip) else { return }
		delegate?.dividerReset(item)
	}
}
