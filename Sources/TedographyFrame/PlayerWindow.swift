import AppKit
import FrameCore

final class PlayerWindow: NSWindow, NSWindowDelegate {
  private let player: Player
  private var staysAwake: NSObjectProtocol?

  init(player: Player) {
    self.player = player
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 1120, height: 630),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    let view = PlayerView(player: player) { [weak self] in self?.toggleFullScreen(nil) }
    contentView = view
    backgroundColor = .black
    titlebarAppearsTransparent = true
    appearance = NSAppearance(named: .darkAqua)
    isMovableByWindowBackground = true
    isReleasedWhenClosed = false
    collectionBehavior = [.fullScreenPrimary]
    contentMinSize = NSSize(width: 480, height: 270)
    delegate = self
    center()
    setFrameAutosaveName("Player")

    player.onPhoto = { [weak view] in view?.show($0, caption: $1, automatic: $2) }
    player.onCaptionsChange = { [weak view] in view?.updateCaption() }
    player.onPlayingChange = { [weak self] in self?.updateStaysAwake() }
    player.screenPixels = { [weak self] in
      guard let screen = self?.screen ?? NSScreen.main else { return CGSize(width: 3840, height: 2160) }
      let scale = screen.backingScaleFactor
      return CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale)
    }
  }

  /// Keeps the display on, and macOS from slowing the app down, only while a show is playing in view.
  private func updateStaysAwake() {
    let needed = player.isPlaying && isVisible && !isMiniaturized
    if needed, staysAwake == nil {
      staysAwake = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Playing a show")
    } else if !needed, let activity = staysAwake {
      ProcessInfo.processInfo.endActivity(activity)
      staysAwake = nil
    }
  }

  func windowDidMiniaturize(_ notification: Notification) { updateStaysAwake() }
  func windowDidDeminiaturize(_ notification: Notification) { updateStaysAwake() }
  func windowWillClose(_ notification: Notification) { player.stop() }

  // Handled here, before the controls, so Space always means play or pause.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, handle(event) { return }
    super.sendEvent(event)
  }

  private func handle(_ event: NSEvent) -> Bool {
    guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
    switch event.keyCode {
    case 49: if !event.isARepeat { player.togglePlaying() }  // Space
    case 124: player.next()  // →
    case 123: player.previous()  // ←
    case 53: if styleMask.contains(.fullScreen) { toggleFullScreen(nil) }  // Esc
    default:
      guard !event.isARepeat else { return false }
      switch event.charactersIgnoringModifiers?.lowercased() {
      case "f": toggleFullScreen(nil)
      case "c": player.toggleCaptions()
      default: return false
      }
    }
    return true
  }
}
