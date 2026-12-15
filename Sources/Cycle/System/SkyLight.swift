import ApplicationServices
import CoreGraphics
import CycleCore
import Foundation
import os

// Private window-server and accessibility SPI. DockDoor Pro 1.8.0 imports the same set
// (see docs/FINDINGS.md). CGS* and _AX* resolve through CoreGraphics / ApplicationServices
// and SLPS* through SkyLight, which Package.swift links from the SDK's private frameworks.
//
// P9 exception (this file): these declarations MAY take raw pointers, because they're C
// functions with no header, and that's what the window server's ABI takes. Each MUST match its
// C symbol's parameters, and each call MUST pass pointers to locals only.
// Each Swift name is the C symbol in lowerCamelCase; `@_silgen_name` binds the symbol.

typealias CGSConnectionID = UInt32

@_silgen_name("CGSMainConnectionID")
func cgsMainConnectionID() -> CGSConnectionID

/// Returns an array of CGImages, one per window ID; nil when the server refuses.
@_silgen_name("CGSHWCaptureWindowList")
func cgsHWCaptureWindowList(
	_ cid: CGSConnectionID,
	_ windowList: UnsafeMutablePointer<CGWindowID>,
	_ count: UInt32,
	_ options: UInt32
) -> Unmanaged<CFArray>?

/// Spaces (as CGSSpaceIDs) that hold each window in `windows`. Mask 0x7 = all spaces.
@_silgen_name("CGSCopySpacesForWindows")
func cgsCopySpacesForWindows(_ cid: CGSConnectionID, _ mask: Int32, _ windows: CFArray)
	-> Unmanaged<CFArray>?

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>)
	-> AXError

@_silgen_name("GetProcessForPID")
func getProcessForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

@_silgen_name("_SLPSSetFrontProcessWithOptions")
private func slpsSetFrontProcessWithOptions(
	_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ windowID: CGWindowID, _ options: UInt32
) -> CGError

@_silgen_name("SLPSPostEventRecordTo")
private func slpsPostEventRecordTo(
	_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ record: UnsafeMutablePointer<UInt8>
) -> CGError

enum SkyLight {
	/// kCPSUserGenerated: the window server treats the switch like a click, so it follows
	/// the window to its Space.
	private static let userGenerated: UInt32 = 0x200

	/// Brings `pid` forward with `windowID` as its front window, switching Spaces if needed.
	static func setFrontProcess(pid: pid_t, windowID: CGWindowID) -> Bool {
		precondition(pid > 0, "only a running process can come forward")
		precondition(windowID != kCGNullWindowID, "a windowless app is activated instead")
		var psn = ProcessSerialNumber()
		guard unsafe getProcessForPID(pid, &psn) == noErr,
			psn.lowLongOfPSN != 0 || psn.highLongOfPSN != 0
		else { return false }
		guard unsafe slpsSetFrontProcessWithOptions(&psn, windowID, userGenerated) == .success
		else { return false }
		makeKeyWindow(psn: &psn, windowID: windowID)
		return true
	}

	/// Posts the window-server event record that makes `windowID` key in its process.
	/// Layout as DockDoor builds it at 0x100b92fa4: a 0x100-byte record, length 0xf8 at
	/// 0x04, type 1 at 0x08, two doubles of 300000.0 (an off-screen location) at 0x20,
	/// 0x10 at 0x3a and the window id at 0x3c. DockDoor posts it once.
	private static func makeKeyWindow(psn: inout ProcessSerialNumber, windowID: CGWindowID) {
		precondition(windowID != kCGNullWindowID, "the record names a window")
		var bytes = [UInt8](repeating: 0, count: 0x100)
		bytes[0x04] = 0xf8
		bytes[0x08] = 0x01
		bytes[0x3a] = 0x10
		// Little-endian, as the window server reads it on every Mac Cycle runs on.
		func put<T: FixedWidthInteger>(_ value: T, at offset: Int) {
			precondition(offset >= 0, "offsets count from the record's start")
			precondition(offset + MemoryLayout<T>.size <= bytes.count, "the value fits the record")
			for i in 0..<MemoryLayout<T>.size {
				bytes[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * i))
			}
		}
		put(300000.0.bitPattern, at: 0x20)
		put(300000.0.bitPattern, at: 0x28)
		put(windowID, at: 0x3c)
		precondition(bytes.count == 0x100, "the record is 0x100 bytes")
		let result = unsafe slpsPostEventRecordTo(&psn, &bytes)
		// The front process has already changed; a window that doesn't become key is still
		// focused by the AX raise that follows, so this is noted, not handled.
		if result != .success {
			Logger.cycle.notice("making window \(windowID) key failed: \(result.rawValue)")
		}
	}
}
