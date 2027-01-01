import Dispatch
import Foundation
import Host
import InputCore
import Synchronization

/// The one place that hands tables of changed keys to macOS. Whoever wants keys
/// changed tells it what should count; the core says which table that gives.
///
/// macOS keeps a table until the keyboard is unplugged or the Mac starts anew,
/// whether this app runs or not. So what is ours is noted down before macOS gets
/// it, and taken out again when it should not count any more. If macOS does not
/// take it out, that is tried again for as long as the app runs.
public final class KeyTables: Sendable {
  /// macOS does not tell when Input Monitoring is granted or taken back.
  static let asksEverySeconds = 5
  /// When the keys do not come back. The app may be about to quit, so these tries
  /// follow at once.
  static let triesToGiveBack = 3
  static let pauseBetweenTriesMs: UInt32 = 50

  private struct State {
    var wishes: [String: [KeyChange]] = [:]
    var isOn = false
    /// While a field waits for a key: it has to see which key it really is.
    var isPaused = false
    var record: TableRecord
    /// Services that got their restricted keys from this run of the app, with the
    /// permission that it has now. An earlier run may have been left out.
    var sureOf: Set<UInt64> = []
    /// Services whose Caps Lock is something else by now.
    var withoutCapsLock: Set<UInt64> = []
    /// Lines of ours may still be there that should be gone, or macOS refused.
    var isStuck = false
    var inputMonitoring: InputMonitoring?
    var status = KeyboardStatus()
    var tellModule: (@Sendable (ModuleProblem?) -> Void)?
    var tellPage: (@Sendable (KeyboardStatus) -> Void)?
    var timer: (any DispatchSourceTimer)?
  }

  let system: any KeyboardSystem
  private let log: @Sendable (String) -> Void
  private let state: Mutex<State>
  /// For the page, which must not wait for macOS.
  private let queue = DispatchQueue(label: "Changed keys", qos: .userInitiated)

  public init(
    folder: URL, system: any KeyboardSystem, log: @escaping @Sendable (String) -> Void
  ) {
    self.system = system
    self.log = log
    let record = TableRecord(folder: folder, startOfTheMac: system.startOfTheMac)
    state = Mutex(State(record: record))
  }
}

// MARK: - What should count

extension KeyTables {
  /// By keyboard. The first call also takes back what an earlier run of the app
  /// left behind.
  func wish(_ changes: [String: [KeyChange]]) {
    state.withLock { state in
      if state.inputMonitoring == nil {
        ask(&state)
        if state.record.isDamaged { log("changed keys: the note of an earlier run is damaged") }
      }
      state.wishes = changes
      setTimer(&state)
      if state.isOn || !state.record.lines.isEmpty { look(&state) }
    }
  }

  /// `tell` hears what does not work, if anything, from any thread.
  func start(_ tell: @escaping @Sendable (ModuleProblem?) -> Void) {
    state.withLock { state in
      state.isOn = true
      state.tellModule = tell
      setTimer(&state)
      look(&state)
    }
  }

  /// When it returns, all keys do again what they did. If macOS does not do its
  /// part, `tell` from the start hears of it, and again once it is done.
  func stop() {
    state.withLock { state in
      state.isOn = false
      guard !state.record.lines.isEmpty else {
        state.tellModule?(nil)
        state.tellModule = nil
        return setTimer(&state)
      }
      look(&state)
      for _ in 1..<Self.triesToGiveBack where state.isStuck {
        usleep(Self.pauseBetweenTriesMs * 1000)
        look(&state)
      }
    }
  }

  /// Keyboards may have come, or the permission.
  func look() { state.withLock { look(&$0) } }

  /// What the timer does: macOS tells of neither.
  func lookAgain() {
    state.withLock { state in
      if state.isStuck || system.inputMonitoring != state.inputMonitoring { look(&state) }
    }
  }

  private func setTimer(_ state: inout State) {
    let isNeeded =
      state.isStuck
      || state.isOn && state.wishes.values.joined().contains { $0.from.isRestricted }
    guard isNeeded != (state.timer != nil) else { return }
    state.timer?.cancel()
    state.timer = nil
    guard isNeeded else { return }
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.setEventHandler { [weak self] in self?.lookAgain() }
    let pause = DispatchTimeInterval.seconds(Self.asksEverySeconds)
    timer.schedule(deadline: .now() + pause, repeating: pause, leeway: .seconds(1))
    timer.activate()
    state.timer = timer
  }
}

// MARK: - For the page

extension KeyTables {
  /// `tell` hears each change, from any thread.
  func tellPage(_ tell: @escaping @Sendable (KeyboardStatus) -> Void) {
    state.withLock { $0.tellPage = tell }
  }

  func lookSoon() { queue.async { self.look() } }

  /// Gives all keys back for a while. `done` is called once that is so.
  func setPaused(_ isPaused: Bool, done: @escaping @Sendable () -> Void = {}) {
    queue.async {
      self.state.withLock { state in
        state.isPaused = isPaused
        self.look(&state)
      }
      done()
    }
  }

  /// Only after the user has asked for it. `done` is called once macOS has an
  /// answer, which can take as long as the user does.
  func askForInputMonitoring(done: @escaping @Sendable () -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
      self.system.askForInputMonitoring()
      self.look()
      done()
    }
  }

  /// For tests: whether the timer runs.
  var looksAgain: Bool { state.withLock { $0.timer != nil } }

  /// Returns when everything that the page asked for so far is done.
  func settle() { queue.sync {} }
}

// MARK: - Handing over

extension KeyTables {
  private func look(_ state: inout State) {
    ask(&state)
    let services = system.services()
    var status = KeyboardStatus()
    status.isListed = services != nil
    status.inputMonitoring = state.inputMonitoring ?? .notDecided
    // No keyboard at all may also be a list that macOS could not make. While the
    // part is on, one that comes is told of anyway.
    state.isStuck =
      !state.record.lines.isEmpty
      && (services == nil || services?.isEmpty == true && !state.isOn)
    for service in services ?? [] {
      guard let id = KeyboardID.of(service) else { continue }
      status.add(id, named: service.name)
      let changes = state.isOn && !state.isPaused ? state.wishes[id] ?? [] : []
      do {
        try bring(service, to: changes, &state)
      } catch {
        status.problems[id] = status.problems[id] ?? error
        if state.record.lines[service.number] != nil { state.isStuck = true }
      }
      if isChangedByOthers(service, state) { status.changedByOthers.insert(id) }
    }
    // What is paused on purpose is no news.
    if state.isPaused { status.problems = state.status.problems }
    if status.problems != state.status.problems {
      for (id, problem) in status.problems.sorted(by: { $0.key < $1.key }) {
        log("changed keys of \(id): \(problem.forLog)")
      }
    }
    if status.isListed != state.status.isListed {
      log("changed keys: macOS \(status.isListed ? "lists" : "does not list") the keyboards")
    }
    if status != state.status { state.tellPage?(status) }
    state.status = status
    setTimer(&state)
    if state.isOn {
      state.tellModule?(status.problem(wanted: state.wishes))
    } else {
      state.tellModule?(state.isStuck ? .keysAreNotBack : nil)
      if !state.isStuck { state.tellModule = nil }
    }
  }

  private func ask(_ state: inout State) {
    let answer = system.inputMonitoring
    guard answer != state.inputMonitoring else { return }
    state.inputMonitoring = answer
    state.sureOf = []
    log("Input Monitoring: \(answer.forLog)")
  }

  private func bring(
    _ service: any KeyboardService, to changes: [KeyChange], _ state: inout State
  ) throws(KeyboardProblem) {
    let before = state.record.lines[service.number] ?? []
    // Then it is none of our business.
    guard !before.isEmpty || !changes.isEmpty else { return }
    guard let table = service.table() else { throw .waitsForAnotherProgram }

    func plan(mayRestricted: Bool) throws(KeyboardProblem) -> KeyPlan {
      do {
        return try KeyPlan(
          table: table, ours: before, changes: changes, mayRestricted: mayRestricted)
      } catch { throw .noPlan }
    }
    let mayRestricted = state.inputMonitoring == .allowed
    let hasRestricted = mayRestricted && changes.contains { $0.from.isRestricted }
    var tables: [[KeyLine]]
    let ours: [OwnKeyLine]
    switch try plan(mayRestricted: mayRestricted) {
    case .blocked: throw .waitsForAnotherProgram
    case .keep(let own):
      tables = hasRestricted && !state.sureOf.contains(service.number) ? [table] : []
      ours = own
    case .set(let new, let own):
      tables = [new]
      ours = own
    }
    // macOS may say that the permission is there while it has just been taken
    // back, and then leaves out the whole table without a word. So the free keys
    // go first, in a table that it always takes.
    if hasRestricted, !tables.isEmpty,
      case .set(let free, _) = try plan(mayRestricted: false)
    {
      tables.insert(free, at: 0)
    }

    // If the app ends in between, either table may be there.
    if !tables.isEmpty {
      do {
        let both = before + ours.filter { !before.contains($0) }
        try state.record.put(both, for: service.number)
      } catch { throw .cannotNote(error.localizedDescription) }
    }
    for table in tables where !service.set(table) { throw .refused }
    if let new = tables.last {
      // The note stays as long as one of our old lines does.
      let gone = Set(before.map(\.line)).subtracting(ours.map(\.line)).subtracting(new)
      if !gone.isEmpty {
        guard let now = service.table(), gone.isDisjoint(with: now) else { throw .refused }
      }
    }
    takeCareOfCapsLock(of: service, changes, isNew: !tables.isEmpty, &state)
    if hasRestricted { state.sureOf.insert(service.number) }
    do {
      try state.record.put(ours, for: service.number)
    } catch {
      // Too much stands there, which does no harm.
      log("changed keys: cannot tidy the note: \(error.localizedDescription)")
    }
  }

  /// On at the moment when it becomes another key, it would stay on, and no key
  /// could switch it off.
  private func takeCareOfCapsLock(
    of service: any KeyboardService, _ changes: [KeyChange], isNew: Bool, _ state: inout State
  ) {
    guard changes.contains(where: { $0.from.name == "caps_lock" && $0.to != $0.from }) else {
      state.withoutCapsLock.remove(service.number)
      return
    }
    let isFirst = state.withoutCapsLock.insert(service.number).inserted
    if isFirst, isNew { service.switchCapsLockOff() }
  }

  private func isChangedByOthers(_ service: any KeyboardService, _ state: State) -> Bool {
    guard let table = service.table() else { return true }
    let ours = state.record.lines[service.number] ?? []
    let rest = try? KeyPlan(table: table, ours: ours, changes: [], mayRestricted: true)
    if case .set(let others, _) = rest { return !others.isEmpty }
    return !table.isEmpty
  }
}
