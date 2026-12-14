import AppKit
import CycleCore
import SwiftUI

/// Theme's colours and animations: the parts that need SwiftUI.
extension Theme {
	enum Colors {
		/// The system accent colour (System Settings → Appearance). `controlAccentColor` is
		/// dynamic, so it follows changes live, and unlike `Color.accentColor` it doesn't
		/// turn grey in Cycle's panels, which never become the active window.
		static let selection = Color(nsColor: .controlAccentColor)
		/// Tiling's marks, drop highlights and preview outlines: the accent colour, unless
		/// it's Graphite, where grey marks would vanish against grey tiles; then blue.
		static var mark: Color {
			let accent = NSColor.controlAccentColor.usingColorSpace(.deviceRGB)
			return (accent?.saturationComponent ?? 0) < 0.15
				? Color(nsColor: .systemBlue) : Color(nsColor: .controlAccentColor)
		}
		static let close = Color(red: 1.0, green: 0.37, blue: 0.34)
		static let minimize = Color(red: 1.0, green: 0.74, blue: 0.18)
		static let fullScreen = Color(red: 0.16, green: 0.79, blue: 0.25)
		static let quit = Color(red: 0.62, green: 0.40, blue: 0.95)
		static let hide = Color.gray
	}

	enum Motion {
		/// Quick and interruptible, so rapid steps (scrolling, held arrows) flow into one
		/// another instead of queueing.
		static let selection = Animation.snappy(duration: 0.16)
		static let fade = Animation.easeOut(duration: 0.15)
	}
}
