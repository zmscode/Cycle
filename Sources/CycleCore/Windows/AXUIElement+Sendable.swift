import ApplicationServices

// P9 exception: AXUIElement is an immutable CF reference to another app's UI element, and
// the AX client API may be called from any thread; Cycle calls it from its enumeration and
// tiling queues. Apple's SDK doesn't mark it Sendable, so this says so once, here.
extension AXUIElement: @retroactive @unchecked Sendable {}
