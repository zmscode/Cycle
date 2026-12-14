import ApplicationServices

extension AXUIElement {
	func attribute<T>(_ name: String) -> T? {
		precondition(name.hasPrefix("AX"), "accessibility attributes are named AX…")
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else {
			return nil
		}
		assert(value != nil, "a successful read returns a value")
		return value as? T
	}

	func pointAttribute(_ name: String) -> CGPoint? {
		precondition(name.hasPrefix("AX"), "accessibility attributes are named AX…")
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success,
			let value, CFGetTypeID(value) == AXValueGetTypeID()
		else { return nil }
		var point = CGPoint.zero
		// R7 exception: the guard matched the type ID to `AXValueGetTypeID()`.
		let read = AXValueGetValue(value as! AXValue, .cgPoint, &point)
		assert(!read || point.x.isFinite, "a position is a point on screen")
		return read ? point : nil
	}

	func sizeAttribute(_ name: String) -> CGSize? {
		precondition(name.hasPrefix("AX"), "accessibility attributes are named AX…")
		var value: CFTypeRef?
		guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success,
			let value, CFGetTypeID(value) == AXValueGetTypeID()
		else { return nil }
		var size = CGSize.zero
		// R7 exception: the guard matched the type ID to `AXValueGetTypeID()`.
		let read = AXValueGetValue(value as! AXValue, .cgSize, &size)
		assert(!read || size.width.isFinite, "a size is a number of points")
		return read ? size : nil
	}
}
