import AppKit
import CycleCore
import Synchronization

/// Window thumbnails via `CGSHWCaptureWindowList`, one window per call, as DockDoor's
/// `PreviewCaptureScheduler` does. Results are cached by window id so a session can paint
/// the last image immediately while a fresh one is captured.
final class ThumbnailCache: Sendable {
	struct Captured: Sendable {
		let cgImage: CGImage
		/// Average colour, used to tint the card.
		let tintColor: CGColor
		let capturedAt: Date

		var image: NSImage {
			NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
		}

		var tint: NSColor { NSColor(cgColor: tintColor) ?? .gray }
	}

	/// The most images kept. Past it, the oldest capture goes: a long-running Cycle sees
	/// thousands of windows come and go, and `prune` only runs when a session starts.
	static let cacheMax = 256

	private let cache = Mutex<[CGWindowID: Captured]>([:])
	/// At most three captures at once, so a burst of sessions can't flood the window
	/// server; cancelling a session drops whatever hasn't started.
	private let queue: OperationQueue = {
		let queue = OperationQueue()
		queue.name = "Cycle.capture"
		queue.maxConcurrentOperationCount = 3
		queue.qualityOfService = .userInteractive
		return queue
	}()

	/// Whether previews are on. Off, nothing is captured or handed out, so the private
	/// capture call never runs and Screen Recording isn't needed.
	private var isEnabled: Bool { settings.showPreviews }
	private let settings: Settings

	init(settings: Settings) {
		self.settings = settings
	}

	func cached(_ id: CGWindowID) -> Captured? {
		guard isEnabled else { return nil }
		return cache.withLock { $0[id] }
	}

	/// Captures each id that has no image newer than `maxAge`, off the main thread;
	/// `completion` runs on main per image.
	func capture(
		_ ids: [CGWindowID], best: Bool, maxAge: TimeInterval,
		completion: @escaping @MainActor @Sendable (CGWindowID, Captured) -> Void
	) {
		guard isEnabled else { return }
		precondition(maxAge >= 0, "an age limit is never negative")
		let now = Date()
		let stale = ids.filter { id in
			guard let cached = cached(id) else { return true }
			return now.timeIntervalSince(cached.capturedAt) > maxAge
		}
		precondition(stale.count <= ids.count, "only the windows asked for are captured")
		for id in stale {
			queue.addOperation { [weak self] in
				guard let raw = Self.captureOne(id, best: best) else { return }
				// DockDoor's rule (0x100b54e90 / 0x100b54f58): a capture with no visible
				// pixels failed, and one that's mostly see-through (often a window still
				// drawing) doesn't replace the image already shown.
				let coverage = Self.coverage(raw)
				precondition((0...1).contains(coverage), "coverage is a share of the pixels")
				if coverage == 0 { return }
				if coverage < 0.5, self?.cached(id) != nil { return }
				let image = Self.flattened(raw)
				let captured = Captured(
					cgImage: image, tintColor: Self.averageColor(image).cgColor,
					capturedAt: Date())
				self?.store(captured, for: id)
				DispatchQueue.main.async { MainActor.assumeIsolated { completion(id, captured) } }
			}
		}
	}

	/// For `Cycle --dump`: what the capture pipeline makes of one window.
	static func inspect(_ id: CGWindowID, settings: Settings) -> String {
		guard settings.showPreviews else { return "previews off" }
		precondition(id != kCGNullWindowID, "only a real window is captured")
		guard let raw = captureOne(id, best: false) else { return "no capture" }
		let flat = flattened(raw)
		precondition(flat.width == raw.width, "flattening keeps the size")
		let backdrop =
			backdropColor(raw).flatMap { color in
				color.components.map {
					$0.prefix(3).map { twoPlaces($0) }.joined(separator: " ")
				}
			} ?? "none"
		return "\(raw.width)x\(raw.height) coverage \(twoPlaces(coverage(raw)))"
			+ " flattened \(flat === raw ? "no" : "yes") fill [\(backdrop)]"
			+ " mean \(twoPlaces(meanBrightness(flat)))"
	}

	/// `image` drawn into a `side` × `side` RGBA bitmap (premultiplied). The
	/// context owns its buffer; the bytes are read back from the image it makes.
	private static func samples(
		of image: CGImage, side: Int, quality: CGInterpolationQuality
	) -> PixelSamples? {
		precondition(side > 0 && side <= 64, "samples are a small downscale")
		guard
			// P9 exception: this initializer MAY be called though it takes a raw pointer,
			// because CoreGraphics has no safe one. `data` MUST stay nil, so the context
			// allocates and owns its buffer.
			let context = unsafe CGContext(
				data: nil, width: side, height: side, bitsPerComponent: 8,
				bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
				bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
		else { return nil }
		context.interpolationQuality = quality
		context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
		guard let data = context.makeImage()?.dataProvider?.data as Data?,
			data.count == side * side * 4
		else { return nil }
		let pixels = [UInt8](data)
		precondition(pixels.count == side * side * 4, "four bytes per pixel")
		return PixelSamples(bytes: pixels)
	}

	private static func meanBrightness(_ image: CGImage) -> Double {
		samples(of: image, side: 32, quality: .default)?.meanBrightness ?? 0
	}

	/// Drops captures queued for a session that has ended.
	func cancelPending() {
		queue.cancelAllOperations()
	}

	/// Keeps `captured`, letting the oldest image go when the cache is full.
	private func store(_ captured: Captured, for id: CGWindowID) {
		cache.withLock { images in
			images[id] = captured
			if images.count > Self.cacheMax,
				let oldest = images.min(by: { $0.value.capturedAt < $1.value.capturedAt })?.key
			{
				images[oldest] = nil
			}
			precondition(images.count <= Self.cacheMax, "the cache stays within its bound")
		}
	}

	func prune(keeping ids: Set<CGWindowID>) {
		cache.withLock { $0 = $0.filter { ids.contains($0.key) } }
	}

	private static func captureOne(_ id: CGWindowID, best: Bool) -> CGImage? {
		precondition(id != kCGNullWindowID, "only a real window is captured")
		var wid = id
		guard
			// P9 exception: this call MAY take a pointer and return an unmanaged array, because
			// the SPI has no other form. The count MUST be 1, for the one ID pointed at, and
			// the array MUST be taken retained, exactly once.
			let array = unsafe cgsHWCaptureWindowList(
				cgsMainConnectionID(), &wid, 1, best ? CaptureFlags.best : CaptureFlags.nominal)?
				.takeRetainedValue() as? [CGImage],
			let image = array.first, image.width > 1, image.height > 1
		else { return nil }
		precondition(wid == id, "the server reads the ID; it doesn't change it")
		return image
	}

	/// The share of a capture's pixels that aren't fully transparent, sampled on a grid
	/// (DockDoor's 0x100b5adec does the same count over the raw bytes).
	private static func coverage(_ image: CGImage) -> Double {
		switch image.alphaInfo {
		case .none, .noneSkipFirst, .noneSkipLast: return 1
		default: break
		}
		return samples(of: image, side: 32, quality: .none)?.coverage ?? 1
	}

	/// Translucent windows (see-through terminals, vibrancy sidebars) capture with alpha,
	/// and the switcher's own glass would show through them. This puts the capture on a
	/// solid fill in the average colour of the window's opaque pixels — dark for a dark
	/// terminal, light for a light sidebar — close to the frosted backdrop it has on
	/// screen. Images with (almost) no transparency are returned unchanged.
	private static func flattened(_ image: CGImage) -> CGImage {
		switch image.alphaInfo {
		case .none, .noneSkipFirst, .noneSkipLast: return image
		default: break
		}
		guard let backdrop = backdropColor(image) else { return image }
		let width = image.width
		let height = image.height
		guard
			// P9 exception: this initializer MAY be called though it takes a raw pointer,
			// because CoreGraphics has no safe one. `data` MUST stay nil, so the context
			// allocates and owns its buffer.
			let context = unsafe CGContext(
				data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
				space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
				bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
					| CGBitmapInfo.byteOrder32Little.rawValue)
		else { return image }
		let bounds = CGRect(x: 0, y: 0, width: width, height: height)
		context.setFillColor(backdrop)
		context.fill(bounds)
		context.draw(image, in: bounds)
		let flat = context.makeImage() ?? image
		precondition(flat.width == image.width, "flattening keeps the width")
		precondition(flat.height == image.height, "flattening keeps the height")
		return flat
	}

	/// The fill that goes behind a see-through capture; nil when it needs none.
	private static func backdropColor(_ image: CGImage) -> CGColor? {
		samples(of: image, side: 32, quality: .low)?.backdrop.map {
			CGColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1)
		}
	}

	/// A saturated version of the window's dominant colour: samples a 16×16 downscale,
	/// weights each pixel by its saturation so white and black areas count little, then
	/// clamps saturation and brightness so the card reads as tinted glass.
	private static func averageColor(_ image: CGImage) -> NSColor {
		guard let color = samples(of: image, side: 16, quality: .medium)?.dominant
		else { return .gray }
		let base = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
		let saturation = min(max(base.saturationComponent, 0.35), 0.75)
		precondition((0.35...0.75).contains(saturation), "the tint is never grey nor garish")
		return NSColor(hue: base.hueComponent, saturation: saturation, brightness: 0.55, alpha: 1)
	}
}

/// `x` to two decimal places, for the capture log.
private func twoPlaces(_ x: Double) -> String {
	x.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_US_POSIX")))
}
