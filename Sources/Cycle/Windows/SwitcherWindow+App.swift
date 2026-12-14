import AppKit
import CycleCore

extension SwitcherWindow {
	var app: NSRunningApplication? { NSRunningApplication(processIdentifier: pid) }
	var icon: NSImage? { app?.icon }
}
