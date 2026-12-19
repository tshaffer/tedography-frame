import CoreGraphics

/// The largest centered rectangle with the photo's shape that fits inside `bounds`.
public func fitOnScreen(photo: CGSize, in bounds: CGRect) -> CGRect {
  guard photo.width > 0, photo.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
  let scale = min(bounds.width / photo.width, bounds.height / photo.height)
  let size = CGSize(width: photo.width * scale, height: photo.height * scale)
  return CGRect(
    x: bounds.midX - size.width / 2,
    y: bounds.midY - size.height / 2,
    width: size.width,
    height: size.height
  )
}
