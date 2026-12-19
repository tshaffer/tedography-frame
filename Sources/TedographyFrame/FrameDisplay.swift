import AppKit
import ColorSync

/// The monitor shows play on: the last one a show was made full screen on.
/// Known by the ID macOS gives it, which lasts through unplugging and restarts.
struct FrameDisplay: Equatable {
  let id: String
  let name: String

  init?(_ screen: NSScreen) {
    guard let id = screen.displayUUID else { return nil }
    self.id = id
    name = screen.localizedName
  }

  /// The monitor itself, or nil while it's disconnected.
  @MainActor var screen: NSScreen? { NSScreen.screens.first { $0.displayUUID == id } }

  private static let key = "FrameDisplay"

  static var remembered: FrameDisplay? {
    guard let saved = UserDefaults.standard.dictionary(forKey: key),
          let id = saved["id"] as? String, let name = saved["name"] as? String else { return nil }
    return FrameDisplay(id: id, name: name)
  }

  func remember() { UserDefaults.standard.set(["id": id, "name": name], forKey: Self.key) }

  private init(id: String, name: String) {
    self.id = id
    self.name = name
  }
}

private extension NSScreen {
  var displayUUID: String? {
    guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
          let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
    return CFUUIDCreateString(nil, uuid) as String
  }
}
