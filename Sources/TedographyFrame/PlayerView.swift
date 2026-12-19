import AppKit
import FrameCore
import SwiftUI

/// The photo on black, scaled to fit, with controls that appear when the mouse moves.
final class PlayerView: NSView {
  /// A full-size black sheet with one photo on it. Fading in a whole sheet gives an even
  /// crossfade, even between a landscape photo and a portrait one.
  private final class Sheet: CALayer {
    let photo = CALayer()
    var photoSize = CGSize.zero

    override init() {
      super.init()
      backgroundColor = .black
      allowsGroupOpacity = true
      photo.minificationFilter = .trilinear
      photo.contentsGravity = .resize
      addSublayer(photo)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func fit(_ bounds: CGRect) {
      frame = bounds
      photo.frame = fitOnScreen(photo: photoSize, in: bounds)
    }
  }

  private let player: Player
  private let photos = NSView()
  private let controls: NSHostingView<PlayerControls>
  private var hasShownPhoto = false
  private var hideTimer: Timer?

  init(player: Player, toggleFullScreen: @escaping () -> Void) {
    self.player = player
    controls = NSHostingView(rootView: PlayerControls(player: player, toggleFullScreen: toggleFullScreen))
    super.init(frame: .zero)
    photos.wantsLayer = true
    photos.layer?.backgroundColor = .black
    photos.autoresizingMask = [.width, .height]
    addSubview(photos)
    controls.translatesAutoresizingMaskIntoConstraints = false
    addSubview(controls)
    NSLayoutConstraint.activate([
      controls.centerXAnchor.constraint(equalTo: centerXAnchor),
      controls.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -32),
    ])
    addTrackingArea(NSTrackingArea(
      rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }
  required init?(coder: NSCoder) { nil }

  func show(_ image: CGImage, automatic: Bool) {
    guard let root = photos.layer else { return }
    let sheet = Sheet()
    sheet.photoSize = CGSize(width: image.width, height: image.height)
    sheet.photo.contents = image
    let old = root.sublayers ?? []

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    sheet.fit(photos.bounds)
    root.addSublayer(sheet)
    // The old photos are fully covered once the new one has faded in.
    CATransaction.setCompletionBlock { old.forEach { $0.removeFromSuperlayer() } }
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0
    fade.toValue = 1
    // Never more than 40% of a photo's time, so even a 1-second photo is seen on its own.
    fade.duration = automatic ? min(2, player.secondsPerPhoto * 0.4) : 0.4
    fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    sheet.add(fade, forKey: "fade")
    CATransaction.commit()
    if !hasShownPhoto {
      hasShownPhoto = true
      showControls()
    }
  }

  override func layout() {
    super.layout()
    photos.frame = bounds
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for case let sheet as Sheet in photos.layer?.sublayers ?? [] { sheet.fit(photos.bounds) }
    CATransaction.commit()
  }

  // MARK: Controls

  override func mouseMoved(with event: NSEvent) { showControls() }
  override func mouseEntered(with event: NSEvent) { showControls() }
  override func mouseExited(with event: NSEvent) { hideControls() }

  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 { window?.toggleFullScreen(nil) } else { super.mouseDown(with: event) }
  }

  func showControls() {
    controls.isHidden = false
    controls.animator().alphaValue = 1
    hideTimer?.invalidate()
    let timer = Timer(timeInterval: 3, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.hideControls() }
    }
    RunLoop.main.add(timer, forMode: .common)
    hideTimer = timer
  }

  private func hideControls() {
    hideTimer?.invalidate()
    guard !controls.isHidden else { return }
    let mouse = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }
    if let mouse, controls.frame.contains(mouse), window?.isKeyWindow == true { return showControls() }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.4
      controls.animator().alphaValue = 0
    } completionHandler: { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.controls.alphaValue == 0 else { return }
        self.controls.isHidden = true
      }
    }
    // Only when the pointer is here: it may be in use on the other display.
    if let mouse, bounds.contains(mouse), window?.isKeyWindow == true { NSCursor.setHiddenUntilMouseMoves(true) }
  }
}

struct PlayerControls: View {
  let player: Player
  let toggleFullScreen: () -> Void

  private static let choices: [Double] = [1, 3, 5, 10, 15, 30]

  private var seconds: Binding<Double> {
    Binding(get: { player.secondsPerPhoto }, set: { player.setSecondsPerPhoto($0) })
  }

  var body: some View {
    VStack(spacing: 8) {
      if let problem = player.problem { Text(problem) }
      HStack(spacing: 18) {
        button("Previous", "backward.fill") { player.previous() }
        button(player.isPlaying ? "Pause" : "Play", player.isPlaying ? "pause.fill" : "play.fill") { player.togglePlaying() }
        button("Next", "forward.fill") { player.next() }
        Picker("Time per photo", selection: seconds) {
          ForEach(choices, id: \.self) { Text(timeLabel($0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
        .help("Time per photo")
        button("Full Screen", "arrow.up.left.and.arrow.down.right", action: toggleFullScreen)
      }
    }
    .padding(.horizontal, 22)
    .padding(.vertical, 12)
    .background(.ultraThinMaterial, in: Capsule())
    .environment(\.colorScheme, .dark)
  }

  /// The standard times, plus the show's own if it isn't one of them.
  private var choices: [Double] {
    Self.choices.contains(player.secondsPerPhoto) ? Self.choices : (Self.choices + [player.secondsPerPhoto]).sorted()
  }

  private func button(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { Image(systemName: symbol).font(.title2).frame(width: 28, height: 24) }
      .buttonStyle(.plain)
      .help(name)
      .accessibilityLabel(name)
  }
}

func timeLabel(_ seconds: Double) -> String {
  Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .wide))
}
