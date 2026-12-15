/// A capture drawn down to a small square of RGBA pixels (premultiplied alpha, one byte
/// each), and what the switcher reads from it.
package struct PixelSamples {
	/// A colour, each channel from 0 to 1.
	package struct Color: Equatable {
		package var red: Double
		package var green: Double
		package var blue: Double

		package init(red: Double, green: Double, blue: Double) {
			self.red = red
			self.green = green
			self.blue = blue
		}
	}

	private let bytes: [UInt8]
	private let count: Int

	/// Nil unless `bytes` is whole pixels, at least one.
	package init?(bytes: [UInt8]) {
		guard !bytes.isEmpty, bytes.count.isMultiple(of: 4) else { return nil }
		self.bytes = bytes
		count = bytes.count / 4
	}

	package var meanBrightness: Double {
		var sum = 0.0
		for i in stride(from: 0, to: bytes.count, by: 4) {
			sum += Double(bytes[i]) + Double(bytes[i + 1]) + Double(bytes[i + 2])
		}
		let mean = sum / Double(count * 3) / 255
		precondition((0...1).contains(mean), "brightness is a fraction")
		return mean
	}

	/// The share of pixels that aren't fully transparent.
	package var coverage: Double {
		var visible = 0
		for i in stride(from: 3, to: bytes.count, by: 4) where bytes[i] > 0 { visible += 1 }
		precondition(visible <= count, "at most every pixel is visible")
		return Double(visible) / Double(count)
	}

	/// The colour of a capture's own translucent background — the semi-transparent pixels,
	/// with alpha divided out — so a see-through terminal gets its dark tint and a vibrancy
	/// sidebar its light one, and text stays readable. Nil when under 1% of the capture is
	/// see-through (no flattening needed); the opaque pixels' average when nothing is
	/// partly transparent; dark grey as a last resort.
	package var backdrop: Color? {
		// Sums of colour (alpha divided out) for partly transparent and for opaque pixels.
		var tinted = (r: 0.0, g: 0.0, b: 0.0, count: 0.0)
		var solid = (r: 0.0, g: 0.0, b: 0.0, count: 0.0)
		var transparent = 0
		for i in stride(from: 0, to: bytes.count, by: 4) {
			let alpha = Double(bytes[i + 3]) / 255
			if alpha < 0.98 { transparent += 1 }
			guard alpha > 0.04 else { continue }
			// Premultiplied: divide out alpha to get the colour itself.
			let r = min(Double(bytes[i]) / 255 / alpha, 1)
			let g = min(Double(bytes[i + 1]) / 255 / alpha, 1)
			let b = min(Double(bytes[i + 2]) / 255 / alpha, 1)
			if alpha < 0.95 {
				tinted = (tinted.r + r, tinted.g + g, tinted.b + b, tinted.count + 1)
			} else {
				solid = (solid.r + r, solid.g + g, solid.b + b, solid.count + 1)
			}
		}
		precondition(transparent <= count, "at most every pixel is see-through")
		guard Double(transparent) / Double(count) >= 0.01 else { return nil }
		let source = tinted.count > 0 ? tinted : solid
		precondition(source.r <= source.count, "each channel is at most 1 per pixel")
		guard source.count > 0 else { return Color(red: 0.12, green: 0.12, blue: 0.13) }
		return Color(
			red: source.r / source.count, green: source.g / source.count,
			blue: source.b / source.count)
	}

	/// The average colour, each pixel weighted by its saturation so white and black areas
	/// count little.
	package var dominant: Color {
		var sum = Color(red: 0, green: 0, blue: 0)
		var total = 0.0
		for i in stride(from: 0, to: bytes.count, by: 4) {
			let r = Double(bytes[i]) / 255
			let g = Double(bytes[i + 1]) / 255
			let b = Double(bytes[i + 2]) / 255
			let brightest = max(r, g, b)
			let saturation = brightest == 0 ? 0 : (brightest - min(r, g, b)) / brightest
			let weight = 0.02 + saturation * saturation * brightest
			sum.red += r * weight
			sum.green += g * weight
			sum.blue += b * weight
			total += weight
		}
		precondition(total > 0, "every pixel weighs at least 0.02")
		return Color(red: sum.red / total, green: sum.green / total, blue: sum.blue / total)
	}
}
