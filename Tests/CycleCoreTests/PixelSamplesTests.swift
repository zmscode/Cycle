import CycleCore
import Testing

/// Checks what's read from a capture's pixels: how much is visible, the fill that goes
/// behind a see-through window, and the colour its card is tinted with.
@Suite struct PixelSamplesTests {
	func samples(_ pixels: [[UInt8]]) throws -> PixelSamples {
		try #require(PixelSamples(bytes: pixels.flatMap(\.self)))
	}

	let clear: [UInt8] = [0, 0, 0, 0]
	let white: [UInt8] = [255, 255, 255, 255]
	let red: [UInt8] = [255, 0, 0, 255]
	/// Half-transparent blue, premultiplied.
	let glass: [UInt8] = [0, 0, 128, 128]

	@Test(arguments: [0, 3, 5])
	func partPixelsAreRefused(count: Int) {
		#expect(PixelSamples(bytes: [UInt8](repeating: 0, count: count)) == nil)
	}

	@Test func coverageCountsVisiblePixels() throws {
		#expect(try samples([clear, clear]).coverage == 0)
		#expect(try samples([clear, white, glass, red]).coverage == 0.75)
	}

	@Test func brightnessIsTheMean() throws {
		#expect(try samples([white, clear]).meanBrightness == 0.5)
	}

	@Test func anOpaqueCaptureNeedsNoBackdrop() throws {
		#expect(try samples([white, red]).backdrop == nil)
	}

	@Test func theBackdropIsTheGlassWithAlphaDividedOut() throws {
		let backdrop = try #require(try samples([glass, white, clear]).backdrop)
		#expect(backdrop == PixelSamples.Color(red: 0, green: 0, blue: 1))
	}

	@Test func withNoGlassTheBackdropIsTheOpaqueAverage() throws {
		let backdrop = try #require(try samples([red, clear]).backdrop)
		#expect(backdrop == PixelSamples.Color(red: 1, green: 0, blue: 0))
	}

	@Test func aClearCaptureGetsDarkGrey() throws {
		#expect(try #require(try samples([clear]).backdrop).red == 0.12)
	}

	@Test func colourOutweighsWhite() throws {
		let color = try samples([white, white, white, red]).dominant
		#expect(color.red > 0.99)
		#expect(color.green < 0.1)
	}
}
