// swift-tools-version: 6.2
import PackageDescription

// Every target: Swift 6 (data races are compile errors), unsafe code marked where it's
// used, and no warning left standing.
let strict: [SwiftSetting] = [
	.swiftLanguageMode(.v6),
	.strictMemorySafety(),
	.unsafeFlags(["-warnings-as-errors"]),
]

let package = Package(
	name: "Cycle",
	platforms: [.macOS(.v26)],
	dependencies: [
		// RiftCore: the layout tree, geometry and drop zones behind drag-to-tile.
		.package(
			url: "https://github.com/zmscode/Rift.git",
			revision: "a7143ddd2d80f91a866158103ee5d0ba8877dc4a")
	],
	targets: [
		// The model: layouts, presets, the tiling store, switcher sizing and the config's
		// types. No UI framework, so every rule and every test reaches it.
		.target(
			name: "CycleCore",
			dependencies: [.product(name: "RiftCore", package: "Rift")],
			path: "Sources/CycleCore",
			swiftSettings: strict
		),
		.executableTarget(
			name: "Cycle",
			dependencies: ["CycleCore", .product(name: "RiftCore", package: "Rift")],
			path: "Sources/Cycle",
			swiftSettings: strict,
			// SkyLight's SLPS* SPI (focus across Spaces); its .tbd ships in the SDK.
			linkerSettings: [
				.unsafeFlags(["-F/System/Library/PrivateFrameworks"]),
				.linkedFramework("SkyLight"),
			]
		),
		.testTarget(
			name: "CycleCoreTests",
			dependencies: ["CycleCore", .product(name: "RiftCore", package: "Rift")],
			path: "Tests/CycleCoreTests",
			swiftSettings: strict
		),
	]
)
