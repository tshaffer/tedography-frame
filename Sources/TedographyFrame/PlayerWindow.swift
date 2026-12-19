import AppKit
import FrameCore

final class PlayerWindow: NSWindow, NSWindowDelegate {
  private let player: Player
  private var staysAwake: NSObjectProtocol?
  /// The display the show is full screen on.
  private var fullScreenDisplay: FrameDisplay?
  /// Set while that display is disconnected and the window is hidden, waiting for it.
  private var waiting: (display: FrameDisplay, resume: Bool)? {
    didSet { player.waitingForDisplay = waiting?.display.name }
  }
  var isWaiting: Bool { waiting != nil }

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
    NotificationCenter.default.addObserver(
      self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)

    player.onPhoto = { [weak view] in view?.show($0, caption: $1, automatic: $2) }
    player.onCaptionsChange = { [weak view] in view?.updateCaption() }
    player.onPlayingChange = { [weak self] in self?.updateStaysAwake() }
    player.screenPixels = { [weak self] in
      guard let screen = self?.screen ?? NSScreen.main else { return CGSize(width: 3840, height: 2160) }
      let scale = screen.backingScaleFactor
      return CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale)
    }
  }

  // MARK: The frame's display

  /// Brings the window up to play a show: full screen on the remembered display if it's connected.
  /// A window that's already open stays where it is.
  func open() {
    let isOpen = isVisible || isMiniaturized
    waiting = nil
    if !isOpen, let screen = FrameDisplay.remembered?.screen {
      goFullScreen(on: screen)
      makeKey()
    } else {
      makeKeyAndOrderFront(nil)
    }
  }

  private func goFullScreen(on screen: NSScreen) {
    if self.screen != screen || !isVisible {
      let area = screen.visibleFrame
      let size = NSSize(width: min(1120, area.width), height: min(630, area.height))
      setFrame(
        NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height),
        display: true)
    }
    orderFrontRegardless()
    // The window has to be on the display before macOS will make it full screen there.
    DispatchQueue.main.async { [self] in
      if isVisible, !styleMask.contains(.fullScreen) { toggleFullScreen(nil) }
    }
  }

  func windowDidEnterFullScreen(_ notification: Notification) {
    fullScreenDisplay = screen.flatMap(FrameDisplay.init)
    fullScreenDisplay?.remember()
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    if waiting != nil { return orderOut(nil) }
    // macOS may end full screen itself when the display goes away.
    if let display = fullScreenDisplay, display.screen == nil { return wait(for: display) }
    fullScreenDisplay = nil
  }

  @objc private func displaysChanged() {
    // Displays can come and go for a moment, such as when the Mac wakes.
    NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(displaysSettled), object: nil)
    perform(#selector(displaysSettled), with: nil, afterDelay: 1.5, inModes: [.common])
  }

  @objc private func displaysSettled() {
    if let waiting {
      guard let screen = waiting.display.screen else { return }
      self.waiting = nil
      goFullScreen(on: screen)
      if waiting.resume, !player.isPlaying { player.togglePlaying() }
    } else if let display = fullScreenDisplay, display.screen == nil {
      wait(for: display)
    }
  }

  /// Pauses and hides, so the show doesn't take over another display.
  private func wait(for display: FrameDisplay) {
    waiting = (display, resume: player.isPlaying)
    fullScreenDisplay = nil
    if player.isPlaying { player.togglePlaying() }
    if styleMask.contains(.fullScreen) {
      toggleFullScreen(nil)  // Hidden once that finishes.
    } else {
      orderOut(nil)
    }
  }

  // MARK: Staying awake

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
  func windowWillClose(_ notification: Notification) {
    waiting = nil
    fullScreenDisplay = nil
    player.stop()
  }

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
