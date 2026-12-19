import Foundation

/// The app's own copies of the shows it has been given.
public struct ShowLibrary: Sendable {
  public let folder: URL

  public init(folder: URL) throws {
    self.folder = folder
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  public static func standard() throws -> ShowLibrary {
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    return try ShowLibrary(folder: support.appendingPathComponent("Tedography Frame/Shows", isDirectory: true))
  }

  /// Every readable show, by name.
  public func shows() -> [ShowPackage] {
    let urls = (try? FileManager.default.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    return urls
      .filter { $0.pathExtension == ShowPackage.pathExtension }
      .compactMap { try? ShowPackage(contentsOf: $0) }
      .sorted { $0.show.name.localizedStandardCompare($1.show.name) == .orderedAscending }
  }

  public struct Added: Sendable {
    public let package: ShowPackage
    /// Shows with the same name that this one took the place of.
    public let replaced: [URL]
  }

  /// Copies a show in. One with the same name takes the old one's place, but only
  /// once the new copy is complete and readable.
  @discardableResult
  public func add(_ source: URL) throws -> Added {
    let files = FileManager.default
    _ = try ShowPackage(contentsOf: source)

    let id = UUID().uuidString
    let partial = folder.appendingPathComponent(".\(id).partial", isDirectory: true)
    defer { try? files.removeItem(at: partial) }
    try files.copyItem(at: source, to: partial)
    let name = try ShowPackage(contentsOf: partial).show.name

    let replaced = shows().filter { Self.sameName($0.show.name, name) }.map(\.url)
    let destination = folder.appendingPathComponent("\(id).\(ShowPackage.pathExtension)", isDirectory: true)
    try files.moveItem(at: partial, to: destination)
    for url in replaced { try? files.removeItem(at: url) }
    return Added(package: try ShowPackage(contentsOf: destination), replaced: replaced)
  }

  public func delete(_ package: ShowPackage) throws {
    try FileManager.default.removeItem(at: package.url)
  }

  /// False if the name is empty or another show has it.
  public func rename(_ package: ShowPackage, to newName: String) throws -> Bool {
    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty,
          !shows().contains(where: { $0.url.lastPathComponent != package.url.lastPathComponent && Self.sameName($0.show.name, name) })
    else { return false }
    var renamed = package
    renamed.show.name = name
    try renamed.saveManifest()
    return true
  }

  private static func sameName(_ a: String, _ b: String) -> Bool {
    a.compare(b, options: [.caseInsensitive]) == .orderedSame
  }
}
