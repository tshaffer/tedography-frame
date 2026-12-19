import AppKit
import FrameCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The shows and the player, and what the windows and menus do with them.
@MainActor @Observable
final class FrameModel {
  private(set) var shows: [ShowPackage] = []
  let player = Player()
  @ObservationIgnored private let library: ShowLibrary
  @ObservationIgnored private(set) lazy var playerWindow = PlayerWindow(player: player)

  init() throws {
    library = try ShowLibrary.standard()
    shows = library.shows()
  }

  /// Adds a show and plays it. A new copy of the show that's playing takes over at the next photo.
  func open(_ url: URL) {
    do {
      let playing = player.package?.url.lastPathComponent
      let added = try library.add(url)
      shows = library.shows()
      if let playing, !playerWindow.isWaiting, added.replaced.contains(where: { $0.lastPathComponent == playing }) {
        player.replaceAtNextChange(with: added.package)
        playerWindow.title = added.package.show.name
      } else {
        play(added.package)
      }
    } catch {
      report(error, "Couldn’t open the show")
    }
  }

  func play(_ package: ShowPackage) {
    playerWindow.title = package.show.name
    playerWindow.open()
    player.play(package)
  }

  func rename(_ package: ShowPackage, to name: String) {
    do {
      if try !library.rename(package, to: name) {
        let alert = NSAlert()
        alert.messageText = "The show wasn’t renamed"
        alert.informativeText = "Choose a name that isn’t blank or used by another show."
        alert.runModal()
      }
    } catch { report(error, "Couldn’t rename the show") }
    shows = library.shows()
  }

  func delete(_ package: ShowPackage) {
    if player.package?.url.lastPathComponent == package.url.lastPathComponent { playerWindow.close() }
    do { try library.delete(package) } catch { report(error, "Couldn’t delete the show") }
    shows = library.shows()
  }

  func chooseShow() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [UTType(filenameExtension: ShowPackage.pathExtension, conformingTo: .package)].compactMap { $0 }
    panel.prompt = "Open"
    if panel.runModal() == .OK, let url = panel.url { open(url) }
  }

  private func report(_ error: Error, _ title: String) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = error.localizedDescription
    alert.runModal()
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
  private var model: FrameModel!
  private lazy var libraryWindow: NSWindow = {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 380),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    window.title = "Shows"
    window.collectionBehavior = [.fullScreenNone]
    window.contentViewController = NSHostingController(rootView: LibraryView(model: model))
    window.isReleasedWhenClosed = false
    window.center()
    window.setFrameAutosaveName("Shows")
    return window
  }()

  func applicationWillFinishLaunching(_ notification: Notification) {
    do { model = try FrameModel() } catch {
      let alert = NSAlert(error: error)
      alert.runModal()
      exit(1)
    }
    buildMenu()
  }

  // Comes after application(_:open:) when a show was double-clicked to start the app.
  func applicationDidFinishLaunching(_ notification: Notification) {
    if model.player.package == nil { showLibrary(nil) }
    NSApp.activate()
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    urls.forEach(model.open)
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    model.player.waitingForDisplay == nil
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !hasVisibleWindows { showLibrary(nil) }
    return true
  }

  // MARK: Menu

  @objc private func showLibrary(_ sender: Any?) { libraryWindow.makeKeyAndOrderFront(nil) }
  @objc private func openShow(_ sender: Any?) { model.chooseShow() }
  @objc private func togglePlaying(_ sender: Any?) { model.player.togglePlaying() }
  @objc private func nextPhoto(_ sender: Any?) { model.player.next() }
  @objc private func previousPhoto(_ sender: Any?) { model.player.previous() }

  @objc private func toggleCaptions(_ sender: Any?) { model.player.toggleCaptions() }

  private var canControlShow: Bool { model.player.package != nil && model.player.waitingForDisplay == nil }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(togglePlaying(_:)):
      item.title = model.player.isPlaying ? "Pause" : "Play"
      return canControlShow
    case #selector(nextPhoto(_:)), #selector(previousPhoto(_:)): return canControlShow
    case #selector(toggleCaptions(_:)):
      item.state = model.player.showsCaptions && model.player.hasCaptions ? .on : .off
      return model.player.hasCaptions
    default: return true
    }
  }

  private func buildMenu() {
    let name = "Tedography Frame"
    let main = NSMenu()

    func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
      let menu = NSMenu(title: title)
      menu.items = items
      let item = NSMenuItem()
      item.submenu = menu
      main.addItem(item)
      return menu
    }
    func item(_ title: String, _ action: Selector, _ key: String = "", mine: Bool = false) -> NSMenuItem {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
      if mine { item.target = self }
      return item
    }

    _ = menu(name, [
      item("About \(name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
      .separator(),
      item("Hide \(name)", #selector(NSApplication.hide(_:)), "h"),
      .separator(),
      item("Quit \(name)", #selector(NSApplication.terminate(_:)), "q"),
    ])
    _ = menu("File", [
      item("Open Show…", #selector(openShow(_:)), "o", mine: true),
      item("Close", #selector(NSWindow.performClose(_:)), "w"),
    ])
    _ = menu("Edit", [
      item("Cut", #selector(NSText.cut(_:)), "x"),
      item("Copy", #selector(NSText.copy(_:)), "c"),
      item("Paste", #selector(NSText.paste(_:)), "v"),
      item("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
    let fullScreen = item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f")
    fullScreen.keyEquivalentModifierMask = [.command, .control]
    _ = menu("Playback", [
      item("Play", #selector(togglePlaying(_:)), "p", mine: true),
      item("Next Photo", #selector(nextPhoto(_:)), "", mine: true),
      item("Previous Photo", #selector(previousPhoto(_:)), "", mine: true),
      .separator(),
      item("Show Captions", #selector(toggleCaptions(_:)), "", mine: true),
      fullScreen,
    ])
    NSApp.windowsMenu = menu("Window", [
      item("Shows", #selector(showLibrary(_:)), "0", mine: true),
      item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
    ])
    NSApp.mainMenu = main
  }
}
