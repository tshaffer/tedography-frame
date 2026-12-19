import Foundation

/// The contents of `show.json` in a `.tedframe` package.
public struct Show: Codable, Equatable, Sendable {
  public static let currentFormatVersion = 1

  public struct Settings: Codable, Equatable, Sendable {
    public static let secondsRange: ClosedRange<Double> = 1...86_400

    public var secondsPerPhoto: Double
    public var shuffle: Bool
    public var loop: Bool
    public var captions: Bool

    public init(secondsPerPhoto: Double = 30, shuffle: Bool = false, loop: Bool = true, captions: Bool = false) {
      self.secondsPerPhoto = secondsPerPhoto
      self.shuffle = shuffle
      self.loop = loop
      self.captions = captions
    }
  }

  public struct Photo: Codable, Equatable, Sendable {
    /// Relative to the package, such as `photos/0001.jpg`.
    public var file: String
    public var date: String?
    public var place: String?

    public init(file: String, date: String? = nil, place: String? = nil) {
      self.file = file
      self.date = date
      self.place = place
    }

    /// The text to show over the photo, such as "June 4, 2019 · Florence"; nil if there's none.
    public var caption: String? {
      let parts = [date, place].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
      return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
  }

  public var formatVersion: Int
  public var showId: String
  public var name: String
  public var createdAt: String
  public var settings: Settings
  public var photos: [Photo]

  public init(showId: String, name: String, createdAt: String, settings: Settings, photos: [Photo]) {
    self.formatVersion = Self.currentFormatVersion
    self.showId = showId
    self.name = name
    self.createdAt = createdAt
    self.settings = settings
    self.photos = photos
  }
}

public enum ShowError: LocalizedError, Equatable {
  case notAShow(String)
  case newerFormat(String)
  case noPhotos(String)

  public var errorDescription: String? {
    switch self {
    case .notAShow(let name): "“\(name)” isn’t a show Tedography Frame can read."
    case .newerFormat(let name): "“\(name)” was made for a newer version of Tedography Frame. Update the app to play it."
    case .noPhotos(let name): "“\(name)” has no photos in it."
    }
  }
}

/// A `.tedframe` package on disk.
public struct ShowPackage: Equatable, Sendable {
  public static let pathExtension = "tedframe"

  public let url: URL
  public var show: Show

  private static func manifestURL(_ package: URL) -> URL { package.appendingPathComponent("show.json") }

  public init(contentsOf url: URL) throws {
    let label = url.deletingPathExtension().lastPathComponent
    guard let data = try? Data(contentsOf: Self.manifestURL(url)) else { throw ShowError.notAShow(label) }

    // The version is read by itself first: a newer format may not decode as this one.
    struct Version: Decodable { let formatVersion: Int }
    guard let version = try? JSONDecoder().decode(Version.self, from: data) else { throw ShowError.notAShow(label) }
    guard version.formatVersion <= Show.currentFormatVersion else { throw ShowError.newerFormat(label) }
    guard var show = try? JSONDecoder().decode(Show.self, from: data) else { throw ShowError.notAShow(label) }
    guard !show.photos.isEmpty else { throw ShowError.noPhotos(show.name) }

    let range = Show.Settings.secondsRange
    show.settings.secondsPerPhoto = min(max(show.settings.secondsPerPhoto, range.lowerBound), range.upperBound)
    self.url = url
    self.show = show
  }

  /// Where a photo's file is. The only place that decides this, so a later
  /// format can point outside the package by changing it here.
  public func photoURL(at index: Int) -> URL? {
    guard show.photos.indices.contains(index) else { return nil }
    let root = url.resolvingSymlinksInPath().standardizedFileURL.path + "/"
    let file = url.appendingPathComponent(show.photos[index].file).resolvingSymlinksInPath().standardizedFileURL
    return file.path.hasPrefix(root) ? file : nil
  }

  public func saveManifest() throws {
    try Self.write(show, to: url)
  }

  public static func write(_ show: Show, to package: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    try encoder.encode(show).write(to: manifestURL(package), options: .atomic)
  }
}
