import InputCore
import KeyboardModule
import Synchronization

/// Stands in for the keyboards of macOS, and for its question about Input
/// Monitoring. No key of the Mac changes, and nobody is asked.
public final class MadeUpKeyboards: KeyboardSystem {
  public struct Keyboard: Sendable {
    public var vendor: Int?
    public var product: Int?
    public var isBuiltIn: Bool
    public var name: String?
    /// What can be read.
    public var table: [KeyLine]? = []
    /// What the keys really do.
    public fileprivate(set) var counts: [KeyLine] = []
    public var isCapsLockOn = false

    public init(
      _ name: String?, vendor: Int? = nil, product: Int? = nil, isBuiltIn: Bool = false
    ) {
      (self.name, self.vendor, self.product) = (name, vendor, product)
      self.isBuiltIn = isBuiltIn
    }
  }

  private struct State {
    var keyboards: [UInt64: Keyboard] = [:]
    var nextNumber: UInt64 = 1
    var answer = InputMonitoring.notDecided
    var isReallyAllowed = false
    var answerWhenAsked = InputMonitoring.allowed
    var timesAsked = 0
    var timesToRefuse = 0
    var forgets = false
    var isSilent = false
    var listsNothing = false
    var tablesSet = 0
    var changed: (@Sendable () -> Void)?
  }

  private let state = Mutex(State())
  public let startOfTheMac: String

  public init(startOfTheMac: String = "first") { self.startOfTheMac = startOfTheMac }

  /// Returns the number of its service. A keyboard with two parts is two of them.
  @discardableResult public func plugIn(_ keyboard: Keyboard) -> UInt64 {
    let (number, changed) = state.withLock { state in
      let number = state.nextNumber
      state.nextNumber += 1
      state.keyboards[number] = keyboard
      return (number, state.changed)
    }
    changed?()
    return number
  }

  public func unplug(_ number: UInt64) {
    state.withLock { state in
      state.keyboards[number] = nil
      return state.changed
    }?()
  }

  public func keyboard(_ number: UInt64) -> Keyboard? { state.withLock { $0.keyboards[number] } }

  /// As another program does it.
  public func setTable(_ table: [KeyLine]?, of number: UInt64) {
    state.withLock {
      $0.keyboards[number]?.table = table
      $0.keyboards[number]?.counts = table ?? []
    }
  }

  /// What macOS says, and what it does if that is not the same.
  public func allow(_ answer: InputMonitoring, really: Bool? = nil) {
    state.withLock {
      $0.answer = answer
      $0.isReallyAllowed = really ?? (answer == .allowed)
    }
  }

  public var answerWhenAsked: InputMonitoring {
    get { state.withLock { $0.answerWhenAsked } }
    set { state.withLock { $0.answerWhenAsked = newValue } }
  }
  public var timesAsked: Int { state.withLock { $0.timesAsked } }
  public var tablesSet: Int { state.withLock { $0.tablesSet } }
  public var isWatched: Bool { state.withLock { $0.changed != nil } }
  public func refuseTables(_ refuses: Bool) { refuseTables(times: refuses ? .max : 0) }
  public func refuseTables(times: Int) { state.withLock { $0.timesToRefuse = times } }
  /// It says yes to a table, and nothing happens.
  public func forgetTables(_ forgets: Bool) { state.withLock { $0.forgets = forgets } }
  public func pressCapsLock(of number: UInt64) {
    state.withLock { $0.keyboards[number]?.isCapsLockOn.toggle() }
  }
  /// It does not say which keyboards there are.
  public func beSilent(_ isSilent: Bool) { state.withLock { $0.isSilent = isSilent } }
  /// The list comes, but it is empty.
  public func listNothing(_ nothing: Bool) { state.withLock { $0.listsNothing = nothing } }

  // MARK: As the module sees it

  private struct Service: KeyboardService {
    let number: UInt64
    let keyboard: Keyboard
    let system: MadeUpKeyboards
    var vendor: Int? { keyboard.vendor }
    var product: Int? { keyboard.product }
    var isBuiltIn: Bool { keyboard.isBuiltIn }
    var name: String? { keyboard.name }
    func table() -> [KeyLine]? { system.keyboard(number)?.table }
    func set(_ table: [KeyLine]) -> Bool { system.set(table, of: number) }
    func switchCapsLockOff() {
      system.state.withLock { $0.keyboards[number]?.isCapsLockOn = false }
    }
  }

  public func services() -> [any KeyboardService]? {
    state.withLock { state in
      state.isSilent
        ? nil
        : state.listsNothing
          ? []
          : state.keyboards.sorted { $0.key < $1.key }.map {
            Service(number: $0.key, keyboard: $0.value, system: self)
          }
    }
  }

  /// A table with a restricted key can be read afterwards in any case, but
  /// without the permission the keys go on as before.
  private func set(_ table: [KeyLine], of number: UInt64) -> Bool {
    state.withLock { state in
      guard state.keyboards[number] != nil else { return false }
      guard state.timesToRefuse == 0 else {
        state.timesToRefuse -= 1
        return false
      }
      state.tablesSet += 1
      guard !state.forgets else { return true }
      state.keyboards[number]?.table = table
      let isRestricted = table.contains { line in
        Key.all.contains { $0.isRestricted && $0.isMeant(by: line.from) }
      }
      if state.isReallyAllowed || !isRestricted { state.keyboards[number]?.counts = table }
      return true
    }
  }

  public var inputMonitoring: InputMonitoring { state.withLock { $0.answer } }

  public func askForInputMonitoring() {
    state.withLock {
      $0.timesAsked += 1
      guard $0.answer == .notDecided else { return }
      $0.answer = $0.answerWhenAsked
      $0.isReallyAllowed = $0.answer == .allowed
    }
  }

  public func watch(_ changed: @escaping @Sendable () -> Void) {
    state.withLock { $0.changed = changed }
  }
  public func stopWatching() { state.withLock { $0.changed = nil } }
}

extension Key {
  /// The line that the core makes of this change.
  public static func line(_ from: String, _ to: String) -> KeyLine {
    guard let from = Key(named: from), let to = Key(named: to),
      case .set(let table, _)? = try? KeyPlan(
        table: [], ours: [], changes: [KeyChange(from: from, to: to)], mayRestricted: true)
    else { preconditionFailure("no such keys: \(from), \(to)") }
    return table[0]
  }

  fileprivate func isMeant(by usage: UInt64) -> Bool { Self.usages[name] == usage }
  private static let usages = Dictionary(
    uniqueKeysWithValues: all.map {
      ($0.name, line($0.name, $0.name == "escape" ? "tab" : "escape").from)
    })
}
