import os

extension Logger {
	/// Cycle's log, in Console.app under the `com.zms.Cycle` subsystem.
	package static let cycle = Logger(subsystem: "com.zms.Cycle", category: "Cycle")
}
