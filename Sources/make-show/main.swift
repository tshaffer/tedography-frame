// Makes a .tedframe show by hand, for testing the player:
//   make-show <output.tedframe> <name> <seconds> [--shuffle] [--once] <photo>...
// Photos are only read. The copies follow the rules in the design: no larger than
// 3840 × 3840, upright, color profile kept, other metadata left out.
import Foundation
import FrameCore
import ImageIO
import UniformTypeIdentifiers

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
let shuffle = arguments.contains("--shuffle")
let once = arguments.contains("--once")
arguments.removeAll { $0 == "--shuffle" || $0 == "--once" }
guard arguments.count >= 4, let seconds = Double(arguments[2]) else {
  fail("Usage: make-show <output.tedframe> <name> <seconds> [--shuffle] [--once] <photo>...")
}

let output = URL(fileURLWithPath: arguments[0])
guard !FileManager.default.fileExists(atPath: output.path) else { fail("\(output.path) already exists") }
try FileManager.default.createDirectory(at: output.appendingPathComponent("photos"), withIntermediateDirectories: true)

var photos: [Show.Photo] = []
for path in arguments.dropFirst(3) {
  let options: [CFString: Any] = [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: 3840,
  ]
  let file = String(format: "photos/%04d.jpg", photos.count + 1)
  guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
        let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
        let destination = CGImageDestinationCreateWithURL(
          output.appendingPathComponent(file) as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
  else { fail("Couldn't read \(path)") }
  CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
  guard CGImageDestinationFinalize(destination) else { fail("Couldn't write \(file)") }
  photos.append(.init(file: file))
}

let show = Show(
  showId: UUID().uuidString, name: arguments[1], createdAt: ISO8601DateFormatter().string(from: Date()),
  settings: .init(secondsPerPhoto: seconds, shuffle: shuffle, loop: !once), photos: photos)
try ShowPackage.write(show, to: output)
print("\(output.path): \(photos.count) photos")
