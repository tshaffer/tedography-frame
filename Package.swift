// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "TedographyFrame",
  platforms: [.macOS(.v14)],
  targets: [
    // Everything that can be tested without a window.
    .target(name: "FrameCore"),
    .executableTarget(name: "TedographyFrame", dependencies: ["FrameCore"]),
    .executableTarget(name: "make-show", dependencies: ["FrameCore"]),
    .testTarget(name: "FrameCoreTests", dependencies: ["FrameCore"]),
  ]
)
