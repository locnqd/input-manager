import Dispatch
import InputCore

/// Stands between the modules, the Rust core and the actions:
///
///     module -> Host -> core -> Host -> action queue or scroll gate
///
/// Everything here runs on one queue, one step after the other. So the core
/// sees the events in their order, and nothing needs a lock.
public actor Host {
  /// Three faults of the core within this time are too many.
  static let mostFaults = 3
  static let faultsCountForMs = 60_000.0

  private struct Slot {
    let module: any Module
    var isOn = true
    var isRunning = false
    var problem: ModuleProblem?
    var scrollNeeds: ScrollNeeds = []
    /// Counts the starts, so that a late event of an earlier run is noticed.
    var run = 0
    var faultsAtMs: [Double] = []
  }

  nonisolated let queue = DispatchSerialQueue(label: "Host", qos: .userInteractive)
  public nonisolated var unownedExecutor: UnownedSerialExecutor {
    queue.asUnownedSerialExecutor()
  }

  private let clock: any HostClock
  private var makeCore: @Sendable () throws -> any Recognizer
  private let runAction: @Sendable (Action, Gesture) -> Void
  private let scrollGate: (any ScrollGating)?
  private let statusChanged: @Sendable (HostStatus) -> Void
  private let log: @Sendable (String) -> Void

  private var isEnabled = false
  private var slots: [Slot] = []
  private var core: (any Recognizer)?
  /// The module whose event the core saw last. A wake-up belongs to it too.
  private var latestSender: Int?
  private var touches = UnfinishedTouches()

  private var timer: (any HostTimer)?
  private var wakeAtMs: Double?

  var hasCore: Bool { core != nil }

  /// What the scroll gate was last told to hold back.
  private(set) var scrollBlock = ScrollBlock.nothing
  /// Counts the openings of the gate, so that late news is noticed.
  private var gateOpening = 0
  private var isGateOpen = false
  private var scrollProblem: ModuleProblem?

  public init(
    clock: any HostClock = SystemClock(),
    makeCore: @escaping @Sendable () throws -> any Recognizer,
    runAction: @escaping @Sendable (Action, Gesture) -> Void,
    scrollGate: (any ScrollGating)? = nil,
    statusChanged: @escaping @Sendable (HostStatus) -> Void = { _ in },
    log: @escaping @Sendable (String) -> Void = { _ in }
  ) {
    self.clock = clock
    self.makeCore = makeCore
    self.runAction = runAction
    self.scrollGate = scrollGate
    self.statusChanged = statusChanged
    self.log = log
  }
}

// MARK: - Switching on and off

extension Host {
  /// Adds a module. If it is on, it starts as soon as the Host is enabled.
  public func register(_ module: sending any Module, isOn: Bool = true) {
    slots.append(Slot(module: module, isOn: isOn))
    update()
  }

  public func setEnabled(_ enabled: Bool) {
    if enabled != isEnabled { scrollProblem = nil }
    isEnabled = enabled
    update()
  }

  /// Switching a module on again also clears its problem and that of scrolling.
  public func setModule(_ id: String, isOn: Bool) {
    guard let index = slots.firstIndex(where: { $0.module.id == id }) else { return }
    slots[index].isOn = isOn
    slots[index].problem = nil
    slots[index].faultsAtMs = []
    scrollProblem = nil
    update()
  }

  /// Goes on with other settings, which `makeCore` puts into the core.
  public func replaceCore(_ makeCore: @escaping @Sendable () throws -> any Recognizer) {
    self.makeCore = makeCore
    dropCore()
  }

  /// Opens all devices anew, such as after the Mac slept.
  public func restartModules() {
    for index in slots.indices { stop(index) }
    update()
  }

  /// Closes everything and returns when it is closed. Not to be called from
  /// the queue of the Host.
  public nonisolated func shutDown() {
    queue.sync { assumeIsolated { $0.setEnabled(false) } }
  }

  /// Returns when all events that arrived so far are handled. Not to be called
  /// from the queue of the Host.
  public nonisolated func settle() {
    queue.sync {}
  }

  /// Starts and stops modules, and the scroll gate with them, until all is as
  /// it should be.
  private func update() {
    for index in slots.indices {
      let slot = slots[index]
      let shouldRun = isEnabled && slot.isOn && slot.problem == nil
      if shouldRun && !slot.isRunning { start(index) }
      if !shouldRun && slot.isRunning { stop(index) }
    }
    updateGate()
    let modules = slots.map {
      HostStatus.Module(
        id: $0.module.id, title: $0.module.title, isOn: $0.isOn, problem: $0.problem)
    }
    statusChanged(
      HostStatus(isEnabled: isEnabled, modules: modules, scrollProblem: scrollProblem))
  }

  private func start(_ index: Int) {
    slots[index].run += 1
    let run = slots[index].run
    touches.moduleStarted(index, atMs: clock.nowMs)
    do {
      try slots[index].module.start { [weak self] event in
        self?.receive(event, from: index, run: run)
      }
      slots[index].isRunning = true
      log("\(slots[index].module.id): on")
    } catch {
      slots[index].problem = error
      log("\(slots[index].module.id): cannot start: \(error.message)")
    }
  }

  private func stop(_ index: Int) {
    guard slots[index].isRunning else { return }
    slots[index].module.stop()
    slots[index].isRunning = false
    slots[index].scrollNeeds = []
    // The core may be in the middle of a gesture whose end never comes.
    dropCore()
    log("\(slots[index].module.id): off")
  }

  private func switchOff(_ index: Int, because message: String) {
    slots[index].problem = ModuleProblem(message)
    log("\(slots[index].module.id): \(message)")
    update()
  }
}

// MARK: - The scroll gate

extension Host {
  /// Open only while a module needs it.
  private func updateGate() {
    guard let scrollGate else { return }
    let needs = slots.reduce(into: ScrollNeeds()) { $0.formUnion($1.scrollNeeds) }
    scrollGate.turnWheel(needs.contains(.turnedWheel))
    let shouldBeOpen = !needs.isEmpty && scrollProblem == nil
    guard shouldBeOpen != isGateOpen else { return }
    if shouldBeOpen {
      openGate(scrollGate)
    } else {
      scrollGate.close()
      isGateOpen = false
      log("scrolling: untouched")
    }
  }

  private func openGate(_ scrollGate: any ScrollGating) {
    gateOpening += 1
    let opening = gateOpening
    do {
      // The news comes from the thread that all scrolling waits for.
      try scrollGate.open { [weak self] news in
        guard let self else { return }
        queue.async { self.assumeIsolated { $0.hear(news, ofOpening: opening) } }
      }
      isGateOpen = true
      log("scrolling: goes through the app")
    } catch {
      scrollProblem = error
      log("scrolling: \(error.message)")
    }
  }

  private func hear(_ news: ScrollGateNews, ofOpening opening: Int) {
    guard isGateOpen, opening == gateOpening else { return }
    switch news {
    case .switchedOnAgain(let count):
      log("scrolling: macOS had switched it off, \(count) within a minute")
    case .gaveUp(let problem):
      scrollProblem = problem
      log("scrolling: \(problem.message)")
      update()
    }
  }
}

// MARK: - From an event to its commands

extension Host {
  /// Called by the modules, from any thread. The queue keeps the order.
  private nonisolated func receive(_ event: ModuleEvent, from index: Int, run: Int) {
    queue.async {
      self.assumeIsolated { $0.handle(event, from: index, run: run) }
    }
  }

  private func handle(_ event: ModuleEvent, from index: Int, run: Int) {
    guard slots[index].isRunning, slots[index].run == run else { return }
    switch event {
    case .touch(let report):
      guard touches.lets(report, from: index) else { return }
      latestSender = index
      askCore(atMs: report.atMs) {
        try $0.touch(
          atMs: report.atMs, device: report.device, fingers: report.fingers,
          points: report.points)
      }
    case .scrolling(let needs):
      slots[index].scrollNeeds = needs
      update()
    }
  }

  private func timerRang() {
    // A timer that was set anew may still ring for its old time.
    guard let atMs = wakeAtMs, clock.nowMs >= atMs else { return setTimer(toMs: wakeAtMs) }
    wakeAtMs = nil
    askCore(atMs: atMs) { try $0.wake(atMs: atMs) }
  }

  private func askCore(atMs: Double, _ question: (any Recognizer) throws -> [Command]) {
    do {
      let core = try core ?? makeCore()
      self.core = core
      for command in try question(core) {
        obey(command, atMs: atMs)
        // A command can switch the module off, and the rest is void then.
        if self.core == nil { return }
      }
    } catch {
      coreFailed()
    }
  }

  private func obey(_ command: Command, atMs: Double) {
    switch command {
    case .run(let action, let gesture):
      log("\(gesture) -> \(action.name ?? "unknown")")
      runAction(action, gesture)
    case .blockScroll(let block, let atMostMs):
      scrollBlock = block
      scrollGate?.hold(block, untilMs: atMs + atMostMs)
    case .wake(let afterMs):
      setTimer(toMs: atMs + afterMs)
    case .touchDataUnusable:
      if let latestSender {
        switchOff(latestSender, because: "Touch data is not usable")
      }
    }
  }

  private func setTimer(toMs: Double?) {
    wakeAtMs = toMs
    if timer == nil, toMs != nil {
      timer = clock.makeTimer(on: queue) { [weak self] in
        self?.assumeIsolated { $0.timerRang() }
      }
    }
    timer?.set(toMs: toMs)
  }
}

// MARK: - When the core fails

extension Host {
  /// The next event makes a new core.
  private func coreFailed() {
    dropCore()
    guard let index = latestSender else { return }
    let now = clock.nowMs
    slots[index].faultsAtMs.removeAll { now - $0 > Self.faultsCountForMs }
    slots[index].faultsAtMs.append(now)
    log("core: fault \(slots[index].faultsAtMs.count) within a minute, starting anew")
    if slots[index].faultsAtMs.count >= Self.mostFaults {
      switchOff(index, because: "Stopped after repeated faults")
    }
  }

  /// The only way to let go of a core. All it asked for is void: scrolling is
  /// free, no timer runs, and the next core waits for a new touch.
  private func dropCore() {
    scrollBlock = .nothing
    scrollGate?.hold(.nothing, untilMs: 0)
    core = nil
    touches.leaveOutAll()
    wakeAtMs = nil
    timer = nil
  }
}
