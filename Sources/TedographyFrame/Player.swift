import AppKit
import FrameCore
import Observation
import OSLog

private let log = Logger(subsystem: "com.tedography.frame", category: "player")

/// Plays one show: which photo is up, when the next one is due, and loading it early.
@MainActor @Observable
final class Player {
  private(set) var package: ShowPackage?
  private(set) var isPlaying = false { didSet { onPlayingChange?() } }
  /// Why nothing is showing, if something went wrong.
  private(set) var problem: String?
  /// The name of the display a paused show is waiting for, if it was disconnected.
  var waitingForDisplay: String?

  /// Puts a photo on screen; the flag is true when the show changed it, false when the user did.
  @ObservationIgnored var onPhoto: ((CGImage, _ caption: String?, _ automatic: Bool) -> Void)?
  @ObservationIgnored var onCaptionsChange: (() -> Void)?
  @ObservationIgnored var onPlayingChange: (() -> Void)?
  @ObservationIgnored var screenPixels: () -> CGSize = { CGSize(width: 3840, height: 2160) }

  @ObservationIgnored private var order = PlaybackOrder(count: 1, shuffle: false, loop: false)
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var upNext: (index: Int, task: Task<CGImage?, Never>)?
  /// A newer copy of the show that's playing; it takes over at the next change.
  @ObservationIgnored private var replacement: ShowPackage?
  /// Goes up with every change, so a slow load can tell it's no longer wanted.
  @ObservationIgnored private var change = 0

  var secondsPerPhoto: Double { package?.show.settings.secondsPerPhoto ?? 30 }
  var showsCaptions: Bool { package?.show.settings.captions ?? false }
  /// Whether the show came with any captions to turn on.
  var hasCaptions: Bool { package?.show.photos.contains { $0.caption != nil } ?? false }

  func play(_ package: ShowPackage) {
    let settings = package.show.settings
    self.package = package
    replacement = nil
    upNext = nil
    problem = nil
    order = PlaybackOrder(count: package.show.photos.count, shuffle: settings.shuffle, loop: settings.loop)
    isPlaying = true
    showCurrent(movingForward: true, automatic: true)
  }

  func replaceAtNextChange(with package: ShowPackage) {
    replacement = package
    if !isPlaying { play(package) }
  }

  func stop() {
    change += 1
    timer?.invalidate()
    upNext = nil
    replacement = nil
    package = nil
    isPlaying = false
  }

  func togglePlaying() {
    guard package != nil else { return }
    if isPlaying {
      timer?.invalidate()
      isPlaying = false
    } else if order.next == nil, let package {
      play(package)  // Finished: start over.
    } else {
      isPlaying = true
      schedule()
    }
  }

  func next(automatic: Bool = false) {
    guard package != nil else { return }
    if let replacement { return play(replacement) }
    if order.advance() {
      showCurrent(movingForward: true, automatic: automatic)
    } else {
      timer?.invalidate()
      isPlaying = false  // The end. The last photo stays up.
    }
  }

  func previous() {
    guard package != nil, order.goBack() else { return }
    showCurrent(movingForward: false, automatic: false)
  }

  func setSecondsPerPhoto(_ seconds: Double) {
    guard package != nil else { return }
    package?.show.settings.secondsPerPhoto = seconds
    saveSettings()
    if isPlaying { schedule() }
  }

  func toggleCaptions() {
    guard hasCaptions else { return }
    package?.show.settings.captions.toggle()
    saveSettings()
    onCaptionsChange?()
  }

  private func saveSettings() {
    do { try package?.saveManifest() } catch { log.error("Couldn't save the show's settings: \(error.localizedDescription)") }
  }

  /// Shows the current photo, passing over any that can't be read.
  private func showCurrent(movingForward: Bool, automatic: Bool) {
    change += 1
    timer?.invalidate()
    let thisChange = change
    Task {
      for _ in 0..<(package?.show.photos.count ?? 0) {
        let image = await photo(at: order.current)
        guard thisChange == change else { return }
        if let image {
          onPhoto?(image, package?.show.photos[order.current].caption, automatic)
          upNext = order.next.flatMap { index in load(index).map { (index, $0) } }
          if isPlaying { schedule() }
          return
        }
        log.error("Skipped unreadable photo \(self.order.current + 1) of “\(self.package?.show.name ?? "", privacy: .public)”")
        if !(movingForward ? order.advance() : order.goBack()) {
          isPlaying = false
          return
        }
      }
      isPlaying = false
      problem = "None of the photos in this show could be read."
    }
  }

  private func photo(at index: Int) async -> CGImage? {
    if let upNext, upNext.index == index { return await upNext.task.value }
    return await load(index)?.value
  }

  private func load(_ index: Int) -> Task<CGImage?, Never>? {
    guard let url = package?.photoURL(at: index) else { return nil }
    let pixels = screenPixels()
    return Task { await loadPhoto(url, screenPixels: pixels) }
  }

  private func schedule() {
    timer?.invalidate()
    let timer = Timer(timeInterval: secondsPerPhoto, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.next(automatic: true) }
    }
    // .common keeps the show going while a menu is open.
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }
}
