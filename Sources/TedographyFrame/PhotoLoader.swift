import CoreGraphics
import FrameCore
import Foundation
import ImageIO

/// Reads a photo scaled for the screen, upright, with its colors intact. Off the
/// main thread; nil if the file is missing or unreadable.
func loadPhoto(_ url: URL, screenPixels: CGSize) async -> CGImage? {
  await Task.detached(priority: .userInitiated) {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
          let height = properties[kCGImagePropertyPixelHeight] as? CGFloat
    else { return nil }

    // EXIF orientations 5–8 are turned on their side.
    let sideways = ((properties[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
    let size = sideways ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    let fitted = fitOnScreen(photo: size, in: CGRect(origin: .zero, size: screenPixels))
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: max(1, max(fitted.width, fitted.height).rounded()),
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }.value
}
