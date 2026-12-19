import AppKit
import FrameCore
import SwiftUI

/// The photo on black, scaled to fit, with controls that appear when the mouse moves.
final class PlayerView: NSView {
  /// A full-size black sheet with one photo on it. Fading in a whole sheet gives an even
  /// crossfade, even between a landscape photo and a portrait one.
  private final class Sheet: CALayer {
    let photo = CALayer()
    let caption = CATextLayer()
    var photoSize = CGSize.zero

    override init() {
      super.init()
      backgroundColor = .black
      allowsGroupOpacity = true
      photo.minificationFilter = .trilinear
      photo.contentsGravity = .resize
      addSublayer(photo)
      caption.isWrapped = true
      caption.truncationMode = .end
      caption.opacity = 0
      caption.shadowColor = .black
      caption.shadowOpacity = 0.9
      caption.shadowRadius = 3
      caption.shadowOffset = .zero
      addSublayer(caption)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func fit(_ bounds: CGRect, scale: CGFloat) {
      frame = bounds
      photo.frame = fitOnScreen(photo: photoSize, in: bounds)

      // Bottom left, sized to be read across a room, and kept clear of the controls.
      let margin = max(16, bounds.height * 0.03)
      let font = NSFont.systemFont(ofSize: max(13, bounds.height * 0.021), weight: .medium)
      let width = max(bounds.width * 0.3, bounds.width / 2 - 200 - margin)
      let height = ceil(font.ascender - font.descender + font.leading) * 2
      let text = NSAttributedString(
        string: caption.name ?? "", attributes: [.font: font, .foregroundColor: NSColor.white])
      let size = text.boundingRect(
        with: CGSize(width: width, height: height), options: [.usesLineFragmentOrigin, .usesFontLeading]).size
      caption.string = text
      caption.contentsScale = scale
      caption.frame = CGRect(x: margin, y: margin, width: ceil(size.width) + 2, height: min(height, ceil(size.height) + 2))
    }

    /// Shows the caption, then fades it out after `seconds`; nil leaves it up as long as the photo.
    func showCaption(for seconds: Double?) {
      caption.removeAnimation(forKey: "fade")
      caption.opacity = seconds == nil ? 1 : 0
      guard let seconds else { return }
      let fade = CAKeyframeAnimation(keyPath: "opacity")
      fade.values = [1, 1, 0]
      fade.duration = seconds + 1
      fade.keyTimes = [0, NSNumber(value: seconds / fade.duration), 1]
      caption.add(fade, forKey: "fade")
    }

    func hideCaption() {
      caption.removeAnimation(forKey: "fade")
      caption.opacity = 0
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

  func show(_ image: CGImage, caption: String?, automatic: Bool) {
    guard let root = photos.layer else { return }
    let sheet = Sheet()
    sheet.photoSize = CGSize(width: image.width, height: image.height)
    sheet.photo.contents = image
    sheet.caption.name = caption
    let old = root.sublayers ?? []

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    sheet.fit(photos.bounds, scale: backingScale)
    root.addSublayer(sheet)
    if player.showsCaptions { sheet.showCaption(for: captionTime) }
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

  /// A caption stays up for about 8 seconds, or as long as the photo when that's shorter.
  private var captionTime: Double? { player.secondsPerPhoto < 10 ? nil : 8 }

  /// Shows or hides the current photo's caption after captions are turned on or off.
  func updateCaption() {
    guard let sheet = photos.layer?.sublayers?.last as? Sheet else { return }
    if player.showsCaptions { sheet.showCaption(for: captionTime) } else { sheet.hideCaption() }
  }

  private var backingScale: CGFloat { window?.backingScaleFactor ?? 2 }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    needsLayout = true
  }

  override func layout() {
    super.layout()
    photos.frame = bounds
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for case let sheet as Sheet in photos.layer?.sublayers ?? [] { sheet.fit(photos.bounds, scale: backingScale) }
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
        if player.hasCaptions {
          button(player.showsCaptions ? "Hide Captions" : "Show Captions",
                 player.showsCaptions ? "captions.bubble.fill" : "captions.bubble") { player.toggleCaptions() }
        }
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
