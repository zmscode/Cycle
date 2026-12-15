import ApplicationServices

// P9 exception: AXUIElement MAY be `@unchecked Sendable`, because it's an immutable reference
// that the AX client API takes on any thread, and Apple's SDK doesn't say so. Cycle MUST NOT
// say so anywhere else, and MUST remove this once the SDK does.
extension AXUIElement: @retroactive @unchecked Sendable {}
