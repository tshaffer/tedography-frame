/// The order photos play in. Shuffle shows every photo once before repeating any.
/// What comes next is settled in advance, so the player can load it early.
public struct PlaybackOrder: Sendable {
  private let count: Int
  private let shuffle: Bool
  private let loop: Bool
  private var sequence: [Int]
  private var position = 0

  public init(count: Int, shuffle: Bool, loop: Bool) {
    precondition(count > 0)
    self.count = count
    self.shuffle = shuffle
    self.loop = loop
    self.sequence = shuffle ? (0..<count).shuffled() : Array(0..<count)
    addCycleIfNeeded()
  }

  public var current: Int { sequence[position] }

  /// The photo after this one, or nil at the end of a show that doesn't loop.
  public var next: Int? { position + 1 < sequence.count ? sequence[position + 1] : nil }

  @discardableResult
  public mutating func advance() -> Bool {
    guard next != nil else { return false }
    position += 1
    addCycleIfNeeded()
    return true
  }

  @discardableResult
  public mutating func goBack() -> Bool {
    if position == 0 {
      // A shuffled show has no "before the first photo" to go back to.
      guard loop, !shuffle else { return false }
      sequence.insert(contentsOf: 0..<count, at: 0)
      position = count
    }
    position -= 1
    return true
  }

  private mutating func addCycleIfNeeded() {
    guard loop, position + 1 >= sequence.count else { return }
    var cycle = Array(0..<count)
    if shuffle {
      cycle.shuffle()
      // Don't show the same photo twice in a row where two cycles meet.
      if count > 1, cycle[0] == sequence.last { cycle.swapAt(0, Int.random(in: 1..<count)) }
    }
    sequence += cycle
    // A frame runs for weeks: keep one finished cycle to go back through, and drop the rest.
    let extra = ((position + 1) / count - 1) * count
    if extra > 0 {
      sequence.removeFirst(extra)
      position -= extra
    }
  }
}
