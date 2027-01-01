import CInputCore

/// A key that can change, or be what another one becomes. The core has the
/// list; the order is that of its rows on a page.
public struct Key: Hashable, Comparable, Sendable {
  let place: Int32
  /// The name used in settings, such as "left_command".
  public let name: String

  public static let all: [Key] = {
    var keys: [Key] = []
    while let name = input_core_key_name(Int32(keys.count)) {
      keys.append(Key(place: Int32(keys.count), name: String(cString: name)))
    }
    return keys
  }()
  private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })

  private init(place: Int32, name: String) { (self.place, self.name) = (place, name) }

  public init?(named name: String) {
    guard let key = Self.byName[name] else { return nil }
    self = key
  }

  /// macOS lets only an app with Input Monitoring change what it does.
  public var isRestricted: Bool { input_core_key_is_restricted(place) }

  public static func < (one: Key, other: Key) -> Bool { one.place < other.place }
}

/// This key becomes that key.
public struct KeyChange: Hashable, Sendable {
  public var from: Key
  public var to: Key
  public init(from: Key, to: Key) { (self.from, self.to) = (from, to) }

  /// Those that cannot count without Input Monitoring: changes of restricted
  /// keys, and those of keys that swap places with one. `changes` are all of one
  /// keyboard.
  public static func waiting(in changes: [KeyChange]) -> [KeyChange] {
    var waits = [Bool](repeating: false, count: changes.count + 1)
    let status = input_core_waiting_changes(
      changes.map(InputCoreKeyChange.init), changes.count, &waits)
    guard status == INPUT_CORE_OK else { return [] }
    return zip(changes, waits).filter(\.1).map(\.0)
  }
}

/// One line of the table that macOS keeps for a keyboard, in its numbers.
public struct KeyLine: Hashable, Sendable, Codable {
  public var from: UInt64
  public var to: UInt64
  public init(from: UInt64, to: UInt64) { (self.from, self.to) = (from, to) }
}

/// A line that this app put in, and what another program had there before.
public struct OwnKeyLine: Hashable, Sendable {
  public var line: KeyLine
  public var pushedAside: UInt64?
  public init(_ line: KeyLine, pushedAside: UInt64? = nil) {
    (self.line, self.pushedAside) = (line, pushedAside)
  }
}

/// What has to happen so that the changes count.
public enum KeyPlan: Equatable, Sendable {
  /// The table is right as it is. These lines in it are ours.
  case keep(ours: [OwnKeyLine])
  case set([KeyLine], ours: [OwnKeyLine])
  /// Another program has changed a restricted key there, so macOS would refuse
  /// every table that keeps its line.
  case blocked

  /// `ours` are the lines that this app may have put in earlier. Without
  /// `mayRestricted`, the waiting changes are left out.
  public init(
    table: [KeyLine], ours: [OwnKeyLine], changes: [KeyChange], mayRestricted: Bool
  ) throws(GestureCore.Failure) {
    let most = Int(INPUT_CORE_MOST_LINES_OF_A_KEY) * changes.count
    var newTable = [InputCoreKeyLine](
      repeating: InputCoreKeyLine(), count: table.count + most + 1)
    var newOurs = [InputCoreOwnKeyLine](repeating: InputCoreOwnKeyLine(), count: most + 1)
    var answer = InputCoreKeyPlan()
    let status = input_core_plan_keys(
      table.map(InputCoreKeyLine.init), table.count,
      ours.map(InputCoreOwnKeyLine.init), ours.count,
      changes.map(InputCoreKeyChange.init), changes.count, mayRestricted,
      &newTable, &newOurs, &answer)
    guard status == INPUT_CORE_OK else { throw .broken }
    let own = newOurs.prefix(answer.ours_count).map(OwnKeyLine.init)
    switch answer.kind {
    case INPUT_CORE_KEEP_TABLE: self = .keep(ours: own)
    case INPUT_CORE_SET_TABLE:
      self = .set(newTable.prefix(answer.table_count).map(KeyLine.init), ours: own)
    default: self = .blocked
    }
  }
}

extension Key {
  /// Which of Command, Escape, Return, Delete and Space no key gives any more
  /// once the changes count, on a keyboard that has every key.
  public static func lost(by changes: [KeyChange]) -> [Key] {
    var lost = [Int32](repeating: 0, count: Int(INPUT_CORE_MOST_LOST_KEYS))
    var count = 0
    let status = input_core_lost_keys(
      changes.map(InputCoreKeyChange.init), changes.count, &lost, &count)
    return status == INPUT_CORE_OK ? lost.prefix(count).map { all[Int($0)] } : []
  }
}

extension KeyLine {
  fileprivate init(_ line: InputCoreKeyLine) { self.init(from: line.from, to: line.to) }
}

extension InputCoreKeyLine {
  fileprivate init(_ line: KeyLine) { self.init(from: line.from, to: line.to) }
}

extension InputCoreKeyChange {
  fileprivate init(_ change: KeyChange) {
    self.init(from: change.from.place, to: change.to.place)
  }
}

extension OwnKeyLine {
  fileprivate init(_ own: InputCoreOwnKeyLine) {
    self.init(KeyLine(own.line), pushedAside: own.has_pushed_aside ? own.pushed_aside : nil)
  }
}

extension InputCoreOwnKeyLine {
  fileprivate init(_ own: OwnKeyLine) {
    self.init(
      line: InputCoreKeyLine(own.line), pushed_aside: own.pushedAside ?? 0,
      has_pushed_aside: own.pushedAside != nil)
  }
}
