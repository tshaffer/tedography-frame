import CoreGraphics
import Foundation
import Testing
@testable import FrameCore

private func temporaryFolder() throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("frame-tests-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

@discardableResult
private func makePackage(
  in folder: URL, file: String = "a", name: String = "Italy", photos: [String] = ["photos/0001.jpg"], seconds: Double = 30
) throws -> URL {
  let url = folder.appendingPathComponent("\(file).tedframe")
  try FileManager.default.createDirectory(at: url.appendingPathComponent("photos"), withIntermediateDirectories: true)
  for photo in photos where !photo.contains("..") { try Data(name.utf8).write(to: url.appendingPathComponent(photo)) }
  let show = Show(
    showId: file, name: name, createdAt: "2026-12-19T18:00:00Z",
    settings: .init(secondsPerPhoto: seconds), photos: photos.map { Show.Photo(file: $0) })
  try ShowPackage.write(show, to: url)
  return url
}

@Suite struct PackageTests {
  @Test func readsThePackageInTheDesign() throws {
    let url = try makePackage(in: temporaryFolder())
    let json = """
    { "formatVersion": 1, "showId": "b0c5", "name": "Italy 2019", "createdAt": "2026-12-19T18:00:00Z",
      "settings": { "secondsPerPhoto": 30, "shuffle": true, "loop": true, "captions": false },
      "photos": [ { "file": "photos/0001.jpg", "date": "June 4, 2019", "place": "Florence" }, { "file": "photos/0002.jpg" } ] }
    """
    try Data(json.utf8).write(to: url.appendingPathComponent("show.json"))
    let package = try ShowPackage(contentsOf: url)
    #expect(package.show.name == "Italy 2019")
    #expect(package.show.settings == .init(secondsPerPhoto: 30, shuffle: true, loop: true, captions: false))
    #expect(package.show.photos[0].place == "Florence")
    #expect(package.show.photos[1].date == nil)
    #expect(package.photoURL(at: 0)?.lastPathComponent == "0001.jpg")
    #expect(package.photoURL(at: 2) == nil)
  }

  @Test func saysWhenAShowNeedsANewerApp() throws {
    let url = try makePackage(in: temporaryFolder())
    try Data(#"{ "formatVersion": 2, "somethingNew": true }"#.utf8).write(to: url.appendingPathComponent("show.json"))
    #expect(throws: ShowError.newerFormat("a")) { try ShowPackage(contentsOf: url) }
  }

  @Test func refusesWhatIsNotAShow() throws {
    let folder = try temporaryFolder()
    #expect(throws: ShowError.notAShow("missing")) { try ShowPackage(contentsOf: folder.appendingPathComponent("missing.tedframe")) }
    let empty = try makePackage(in: folder, photos: [])
    #expect(throws: ShowError.noPhotos("Italy")) { try ShowPackage(contentsOf: empty) }
  }

  @Test func keepsTimePerPhotoInRange() throws {
    let folder = try temporaryFolder()
    #expect(try ShowPackage(contentsOf: makePackage(in: folder, file: "fast", seconds: 0)).show.settings.secondsPerPhoto == 1)
    #expect(try ShowPackage(contentsOf: makePackage(in: folder, file: "slow", seconds: 1e9)).show.settings.secondsPerPhoto == 86_400)
  }

  @Test func neverReadsOutsideThePackage() throws {
    let folder = try temporaryFolder()
    let secret = folder.appendingPathComponent("secret.jpg")
    try Data("x".utf8).write(to: secret)
    let url = try makePackage(in: folder, photos: ["../secret.jpg", "photos/ok.jpg"])
    try FileManager.default.removeItem(at: url.appendingPathComponent("photos/ok.jpg"))
    try FileManager.default.createSymbolicLink(at: url.appendingPathComponent("photos/ok.jpg"), withDestinationURL: secret)
    let package = try ShowPackage(contentsOf: url)
    #expect(package.photoURL(at: 0) == nil)
    #expect(package.photoURL(at: 1) == nil)
  }
}

@Suite struct OrderTests {
  private func play(_ order: inout PlaybackOrder, _ steps: Int) -> [Int] {
    (0..<steps).map { _ in
      defer { order.advance() }
      return order.current
    }
  }

  @Test func playsInOrderAndLoops() {
    var order = PlaybackOrder(count: 3, shuffle: false, loop: true)
    let played = play(&order, 7)
    #expect(played == [0, 1, 2, 0, 1, 2, 0])
  }

  @Test func stopsAtTheEndWithoutLoop() {
    var order = PlaybackOrder(count: 2, shuffle: false, loop: false)
    let moved1 = order.advance()
    #expect(moved1)
    #expect(order.next == nil)
    let moved2 = order.advance()
    #expect(!moved2)
    #expect(order.current == 1)
  }

  @Test(arguments: [2, 3, 10])
  func shuffleShowsEveryPhotoBeforeRepeating(count: Int) {
    var order = PlaybackOrder(count: count, shuffle: true, loop: true)
    let played = play(&order, count * 50)
    for start in stride(from: 0, to: played.count, by: count) {
      #expect(Set(played[start..<start + count]).count == count)
    }
    for (a, b) in zip(played, played.dropFirst()) { #expect(a != b) }
  }

  @Test func nextIsWhatActuallyComesNext() {
    var order = PlaybackOrder(count: 4, shuffle: true, loop: true)
    for _ in 0..<100 {
      let next = order.next
      order.advance()
      #expect(order.current == next)
    }
  }

  @Test func goesBackTheWayItCame() {
    var order = PlaybackOrder(count: 5, shuffle: true, loop: true)
    let played = play(&order, 8)
    for index in played[3...].reversed() {
      let moved3 = order.goBack()
      #expect(moved3)
      #expect(order.current == index)
    }
    var start = PlaybackOrder(count: 3, shuffle: false, loop: true)
    let moved4 = start.goBack()
    #expect(moved4)
    #expect(start.current == 2)
    var once = PlaybackOrder(count: 3, shuffle: false, loop: false)
    let moved5 = once.goBack()
    #expect(!moved5)
  }

  @Test func onePhotoKeepsPlaying() {
    var order = PlaybackOrder(count: 1, shuffle: true, loop: true)
    let played = play(&order, 20)
    #expect(played == Array(repeating: 0, count: 20))
  }
}

@Suite struct FitTests {
  let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)

  @Test(arguments: [
    (CGSize(width: 3840, height: 2560), CGSize(width: 2160, height: 1440)),  // landscape
    (CGSize(width: 2560, height: 3840), CGSize(width: 960, height: 1440)),  // portrait
    (CGSize(width: 3840, height: 960), CGSize(width: 2560, height: 640)),  // panorama
    (CGSize(width: 320, height: 180), CGSize(width: 2560, height: 1440)),  // small: enlarged
  ])
  func fits(photo: CGSize, expected: CGSize) {
    let rect = fitOnScreen(photo: photo, in: screen)
    #expect(abs(rect.width - expected.width) < 0.01 && abs(rect.height - expected.height) < 0.01)
    #expect(abs(rect.midX - 1280) < 0.01 && abs(rect.midY - 720) < 0.01)
  }
}

@Suite struct LibraryTests {
  @Test func sameNameReplaces() throws {
    let folder = try temporaryFolder()
    let library = try ShowLibrary(folder: folder.appendingPathComponent("library"))
    let first = try library.add(makePackage(in: folder, file: "one", name: "Italy"))
    try library.add(makePackage(in: folder, file: "two", name: "Japan"))
    let again = try library.add(makePackage(in: folder, file: "three", name: "italy", photos: ["photos/1.jpg", "photos/2.jpg"]))
    #expect(again.replaced.map(\.lastPathComponent) == [first.package.url.lastPathComponent])
    #expect(library.shows().map(\.show.name) == ["italy", "Japan"])
    #expect(library.shows()[0].show.photos.count == 2)
  }

  @Test func aBadShowLeavesTheOldOne() throws {
    let folder = try temporaryFolder()
    let library = try ShowLibrary(folder: folder.appendingPathComponent("library"))
    _ = try library.add(makePackage(in: folder))
    #expect(throws: ShowError.self) { try library.add(makePackage(in: folder, file: "bad", photos: [])) }
    #expect(library.shows().count == 1)
    #expect(try FileManager.default.contentsOfDirectory(atPath: library.folder.path).count == 1)
  }

  @Test func renamesAndDeletes() throws {
    let folder = try temporaryFolder()
    let library = try ShowLibrary(folder: folder.appendingPathComponent("library"))
    let italy = try library.add(makePackage(in: folder, file: "one", name: "Italy")).package
    _ = try library.add(makePackage(in: folder, file: "two", name: "Japan"))
    #expect(try !library.rename(italy, to: "japan"))
    #expect(try !library.rename(italy, to: "  "))
    #expect(try library.rename(italy, to: "Florence"))
    #expect(library.shows().map(\.show.name) == ["Florence", "Japan"])
    try library.delete(italy)
    #expect(library.shows().map(\.show.name) == ["Japan"])
  }
}

@Test func captionsUseWhateverThePhotoHas() {
  func caption(_ date: String?, _ place: String?) -> String? {
    Show.Photo(file: "a.jpg", date: date, place: place).caption
  }
  #expect(caption("June 4, 2019", "Florence") == "June 4, 2019 · Florence")
  #expect(caption(nil, "Florence") == "Florence")
  #expect(caption("June 4, 2019", " ") == "June 4, 2019")
  #expect(caption(nil, nil) == nil)
}
