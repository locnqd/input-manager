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
  /// How often a module that cannot start is tried again.
  static let triesAgainAfterMs = 5000.0
  /// A trackpad that fell silent so often within `faultsCountForMs` is broken.
  static let mostSilences = 3
  /// So often within `faultsCountForMs` a module is started anew because devices
  /// came or went. After that it waits. Otherwise a Mac that names its trackpads
  /// differently each time would end every touch.
  static let mostDeviceChanges = 10
  /// Right after the user granted the permission, macOS may still refuse the
  /// scroll gate. So it is tried a few times more.
  static let gateTries = 5
  static let gateTriesAgainAfterMs = 2000.0
  /// When to look for other devices, after a start and after each notice. One
  /// trackpad appears in several steps, and may be listed later than macOS tells
  /// of it. One that comes during a start may not be told of at all. The first
  /// look comes before a trackpad that is gone counts as silent.
  static let looksForDevicesAfterMs = [500.0, 1500, 3000]

  private struct Slot {
    let module: any Module
    var isOn = true
    var isRunning = false
    var problem: ModuleProblem?
    /// What the module said itself, while it runs or after it stopped.
    var trouble: ModuleProblem?
    var scrollNeeds: ScrollNeeds = []
    /// It could not start, which may be over soon: a trackpad comes back.
    var isTriedAgain = false
    /// Counts the starts, so that a late event of an earlier run is noticed.
    var run = 0
    var faultsAtMs: [Double] = []
    var silencesAtMs: [Double] = []
    /// When to look for other devices, the next time first.
    var looksAtMs: [Double] = []
    var deviceChangesAtMs: [Double] = []
  }

  nonisolated let queue = DispatchSerialQueue(label: "Host", qos: .userInteractive)
  public nonisolated var unownedExecutor: UnownedSerialExecutor {
    queue.asUnownedSerialExecutor()
  }

  private let clock: any HostClock
  private var makeCore: @Sendable () throws -> any Recognizer
  private let runAction: @Sendable (Action, Gesture, _ dueAtMs: Double) -> Void
  private let dropActions: @Sendable () -> Void
  private let scrollGate: (any ScrollGating)?
  private let statusChanged: @Sendable (HostStatus) -> Void
  private let log: @Sendable (String) -> Void

  private var isEnabled = false
  /// Another user is at the Mac.
  private var isAway = false
  private var isAsleep = false
  private var slots: [Slot] = []
  private var core: (any Recognizer)?
  /// The module whose event the core saw last. A wake-up belongs to it too.
  private var latestSender: Int?
  private var touches = UnfinishedTouches()
  nonisolated let inbox = Inbox()

  private var timer: (any HostTimer)?
  private var wakeAtMs: Double?
  /// Only there while a module cannot start.
  private var secondTry: (any HostTimer)?
  /// Only there for a few seconds after a start or a notice.
  private var deviceLook: (any HostTimer)?
  /// Only there while a finger is down.
  private var silenceCheck: (any HostTimer)?
  private var lastStatus: HostStatus?

  var hasCore: Bool { core != nil }

  /// What the scroll gate was last told to hold back.
  private(set) var scrollBlock = ScrollBlock.nothing
  /// Counts the openings of the gate, so that late news is noticed.
  private var gateOpening = 0
  private var isGateOpen = false
  private var scrollProblem: ModuleProblem?
  /// Only there while the gate is tried again.
  private var nextGateTry: (any HostTimer)?
  private var gateTriesLeft = Host.gateTries

  /// `runAction` gets the time at which the action was due, by `clock`. It lies
  /// in the past if something held up the Host. `dropActions` is called when a
  /// module went off: what has not begun yet must not run any more.
  public init(
    clock: any HostClock = SystemClock(),
    makeCore: @escaping @Sendable () throws -> any Recognizer,
    runAction: @escaping @Sendable (Action, Gesture, _ dueAtMs: Double) -> Void,
    dropActions: @escaping @Sendable () -> Void = {},
    scrollGate: (any ScrollGating)? = nil,
    statusChanged: @escaping @Sendable (HostStatus) -> Void = { _ in },
    log: @escaping @Sendable (String) -> Void = { _ in }
  ) {
    self.clock = clock
    self.makeCore = makeCore
    self.runAction = runAction
    self.dropActions = dropActions
    self.scrollGate = scrollGate
    self.statusChanged = statusChanged
    self.log = log
  }

  /// Nobody called `shutDown`. An open gate would stay in the way of scrolling.
  isolated deinit {
    for slot in slots where slot.isRunning { slot.module.stop() }
    scrollGate?.close()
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
    if enabled != isEnabled { forgetScrollProblem() }
    isEnabled = enabled
    update()
  }

  /// Switching a module on again also clears its problem and that of scrolling. A
  /// module in trouble starts anew for that.
  public func setModule(_ id: String, isOn: Bool) {
    guard let index = slots.firstIndex(where: { $0.module.id == id }) else { return }
    slots[index].isOn = isOn
    slots[index].problem = nil
    slots[index].isTriedAgain = false
    slots[index].faultsAtMs = []
    slots[index].silencesAtMs = []
    if slots[index].trouble != nil { stop(index) }
    forgetScrollProblem()
    update()
  }

  /// After the scroll gate gave up.
  public func openScrollGateAgain() {
    forgetScrollProblem()
    update()
  }

  /// Goes on with other settings from now on, without a restart. First what was
  /// begun leads to nothing: scrolling is free, and what waits is dropped. The
  /// changes are made in the order of the calls.
  public nonisolated func change(to settings: HostSettings) {
    send(.settings(settings))
  }

  private func take(_ settings: HostSettings) {
    forget()
    makeCore = settings.makeCore
    settings.changeActions()
    for (id, section) in settings.sections {
      slots.first { $0.module.id == id }?.module.take(section)
    }
    for (id, isOn) in settings.modulesOn {
      // A module that is still on keeps its problem.
      if slots.contains(where: { $0.module.id == id && $0.isOn != isOn }) {
        setModule(id, isOn: isOn)
      }
    }
    setEnabled(settings.isEnabled)
  }

  /// Opens all devices anew, such as after the Mac slept.
  public nonisolated func restartModules() {
    send(.openAllAnew)
  }

  private func openAllAnew() {
    log("opening all devices anew")
    isAsleep = false
    for index in slots.indices {
      stop(index)
      slots[index].deviceChangesAtMs = []
    }
    // It could not be opened. Maybe it can now.
    if scrollProblem != nil, gateTriesLeft < Self.gateTries { forgetScrollProblem() }
    update()
  }

  /// Closes everything while another user is at the Mac, and opens it again.
  /// What the user switched on stays on. Not to be called from the queue of the
  /// Host.
  public nonisolated func setAway(_ isAway: Bool) {
    queue.sync {
      assumeIsolated {
        $0.takeLetters()
        $0.isAway = isAway
        $0.log(isAway ? "another user is at the Mac" : "the user is back")
        $0.update()
      }
    }
  }

  /// Closes everything until `restartModules`. To be called before the Mac sleeps:
  /// the clock stands still then, and a tap that waits would act on waking up. Not
  /// to be called from the queue of the Host.
  public nonisolated func fallAsleep() {
    queue.sync {
      assumeIsolated {
        $0.takeLetters()
        $0.isAsleep = true
        $0.update()
      }
    }
  }

  private func forget() {
    dropCore()
    dropActions()
  }

  /// Closes everything and returns when it is closed. Not to be called from
  /// the queue of the Host.
  public nonisolated func shutDown() {
    queue.sync {
      assumeIsolated {
        // New settings that wait would open everything again.
        $0.takeLetters()
        $0.setEnabled(false)
      }
    }
  }

  /// Returns when all events that arrived so far are handled. Not to be called
  /// from the queue of the Host.
  public nonisolated func settle() {
    queue.sync { assumeIsolated { $0.takeLetters() } }
  }

  /// Starts and stops modules, and the scroll gate with them, until all is as
  /// it should be.
  private func update() {
    for index in slots.indices {
      let slot = slots[index]
      let shouldRun = mayRun && slot.isOn && (slot.problem == nil || slot.isTriedAgain)
      if shouldRun && !slot.isRunning { start(index) }
      if !shouldRun && slot.isRunning { stop(index) }
    }
    updateGate()
    let modules = slots.map {
      HostStatus.Module(
        id: $0.module.id, title: $0.module.title, isOn: $0.isOn, problem: $0.problem,
        trouble: $0.trouble, changesScrolling: !$0.scrollNeeds.isEmpty)
    }
    let status = HostStatus(
      isEnabled: isEnabled, modules: modules, scrollProblem: scrollProblem)
    if status != lastStatus { statusChanged(status) }
    lastStatus = status
    planSecondTry()
  }

  private var mayRun: Bool { isEnabled && !isAway && !isAsleep }

  private func planSecondTry() {
    guard mayRun, slots.contains(where: { $0.isOn && $0.isTriedAgain }) else {
      secondTry = nil
      return
    }
    let timer =
      secondTry
      ?? clock.makeTimer(on: queue) { [weak self] in self?.assumeIsolated { $0.update() } }
    secondTry = timer
    timer.set(toMs: clock.nowMs + Self.triesAgainAfterMs)
  }

  private func start(_ index: Int) {
    slots[index].run += 1
    let run = slots[index].run
    let couldNotStart = slots[index].problem
    slots[index].trouble = nil
    do {
      try slots[index].module.start { [weak self] event in
        self?.receive(event, from: index, run: run)
      }
      // Opening a device can take long, and only now is anybody listening.
      touches.moduleStarted(index, atMs: clock.nowMs)
      slots[index].isRunning = true
      slots[index].problem = nil
      slots[index].isTriedAgain = false
      log("\(slots[index].module.id): on")
      planLooks(at: index)
    } catch {
      slots[index].problem = error
      slots[index].isTriedAgain = true
      if error != couldNotStart {
        log("\(slots[index].module.id): cannot start: \(error.message)")
      }
    }
  }

  private func stop(_ index: Int) {
    guard slots[index].isRunning else { return }
    slots[index].module.stop()
    slots[index].isRunning = false
    slots[index].scrollNeeds = []
    slots[index].trouble = nil
    slots[index].looksAtMs = []
    setDeviceLook()
    touches.moduleStopped(index)
    // The core may be in the middle of a gesture whose end never comes.
    forget()
    log("\(slots[index].module.id): off")
  }

  private func planLooks(at index: Int) {
    let now = clock.nowMs
    slots[index].looksAtMs = Self.looksForDevicesAfterMs.map { now + $0 }
    setDeviceLook()
  }

  private func setDeviceLook() {
    guard let next = slots.compactMap(\.looksAtMs.first).min() else {
      deviceLook = nil
      return
    }
    let timer =
      deviceLook
      ?? clock.makeTimer(on: queue) { [weak self] in
        self?.assumeIsolated { $0.lookForDevices() }
      }
    deviceLook = timer
    timer.set(toMs: next)
  }

  /// A module is only started anew if that makes a difference: it ends the touch
  /// that is going on.
  private func lookForDevices() {
    let now = clock.nowMs
    for index in slots.indices where slots[index].looksAtMs.contains(where: { $0 <= now }) {
      slots[index].looksAtMs.removeAll { $0 <= now }
      guard slots[index].module.hasOtherDevices() else { continue }
      slots[index].deviceChangesAtMs.removeAll { now - $0 > Self.faultsCountForMs }
      if slots[index].deviceChangesAtMs.count >= Self.mostDeviceChanges {
        log("\(slots[index].module.id): devices come and go too often, looking again later")
        slots[index].looksAtMs = [slots[index].deviceChangesAtMs[0] + Self.faultsCountForMs + 1]
        continue
      }
      slots[index].deviceChangesAtMs.append(now)
      log("\(slots[index].module.id): devices came or went")
      stop(index)
      update()
    }
    setDeviceLook()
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
      gateTriesLeft = Self.gateTries
      nextGateTry = nil
      log("scrolling: goes through the app")
    } catch {
      scrollProblem = error
      log("scrolling: \(error.message)")
      planNextGateTry()
    }
  }

  private func planNextGateTry() {
    gateTriesLeft -= 1
    guard gateTriesLeft > 0 else {
      nextGateTry = nil
      return
    }
    let timer =
      nextGateTry
      ?? clock.makeTimer(on: queue) { [weak self] in
        self?.assumeIsolated {
          // Whoever closed the gate meanwhile does not want it.
          guard $0.nextGateTry != nil else { return }
          $0.scrollProblem = nil
          $0.update()
        }
      }
    nextGateTry = timer
    timer.set(toMs: clock.nowMs + Self.gateTriesAgainAfterMs)
  }

  private func forgetScrollProblem() {
    scrollProblem = nil
    nextGateTry = nil
    gateTriesLeft = Self.gateTries
  }

  private func hear(_ news: ScrollGateNews, ofOpening opening: Int) {
    guard isGateOpen, opening == gateOpening else { return }
    switch news {
    case .switchedOnAgain(let count):
      log("scrolling: macOS had switched it off, \(count) times lately")
    case .gaveUp(let problem):
      scrollProblem = problem
      log("scrolling: \(problem.message)")
      update()
    }
  }
}

// MARK: - From an event to its commands

extension Host {
  /// Called by the modules, from any thread.
  private nonisolated func receive(_ event: ModuleEvent, from index: Int, run: Int) {
    send(.event(event, sender: index, run: run))
  }

  /// The inbox keeps the order, also between touches and new settings.
  private nonisolated func send(_ content: Inbox.Content) {
    guard inbox.put(Inbox.Letter(content: content, arrivedAtMs: clock.nowMs)) else { return }
    takeLettersSoon()
  }

  private nonisolated func takeLettersSoon() {
    queue.async { self.assumeIsolated { $0.takeLetters() } }
  }

  /// Comes before anything else that the Host does, such as for a timer: what
  /// arrived earlier counts first.
  private func takeLetters() {
    for letter in inbox.takeAll() { handle(letter) }
  }

  private func handle(_ letter: Inbox.Letter) {
    switch letter.content {
    case .event(let event, let sender, let run):
      guard slots[sender].run == run else { return }
      if !slots[sender].isRunning {
        // What it could not undo is the only thing that still matters.
        guard case .trouble = event else { return }
      }
      handle(event, from: sender, arrivedAtMs: letter.arrivedAtMs)
    case .settings(let settings): take(settings)
    case .openAllAnew: openAllAnew()
    }
  }

  private func handle(_ event: ModuleEvent, from index: Int, arrivedAtMs: Double) {
    switch event {
    case .touch(let report):
      let isLet = touches.lets(report, from: index, nowMs: arrivedAtMs)
      if report.fingers == 0 || silenceCheck == nil { planSilenceCheck() }
      guard isLet else { return }
      wakeCore(untilMs: report.atMs)
      // That can switch the module off.
      guard slots[index].isRunning else { return }
      latestSender = index
      askCore(atMs: report.atMs) {
        try $0.touch(
          atMs: report.atMs, device: report.device, fingers: report.fingers,
          points: report.points)
      }
    case .scrolling(let needs):
      slots[index].scrollNeeds = needs
      update()
    case .devicesChanged: planLooks(at: index)
    case .trouble(let problem):
      guard problem != slots[index].trouble else { return }
      slots[index].trouble = problem
      log(
        "\(slots[index].module.id): \(problem == nil ? "all works again" : "a part does not work")")
      update()
    }
  }

  private func planSilenceCheck() {
    guard let oldest = touches.longestUnheardMs else {
      silenceCheck = nil
      return
    }
    let timer =
      silenceCheck
      ?? clock.makeTimer(on: queue) { [weak self] in
        self?.assumeIsolated {
          $0.takeLetters()
          $0.checkSilence()
        }
      }
    silenceCheck = timer
    timer.set(toMs: oldest + UnfinishedTouches.silenceMs + 1)
  }

  /// While a finger is down, a trackpad never stops reporting. If it does, it is
  /// opened anew, as the next touch might be lost too.
  private func checkSilence() {
    let now = clock.nowMs
    for index in touches.silentModules(nowMs: now) where slots[index].isRunning {
      slots[index].silencesAtMs.removeAll { now - $0 > Self.faultsCountForMs }
      slots[index].silencesAtMs.append(now)
      if slots[index].silencesAtMs.count >= Self.mostSilences {
        switchOff(index, because: "Touches end without a word from the trackpad")
      } else {
        log("\(slots[index].module.id): fell silent during a touch")
        stop(index)
        update()
      }
    }
    planSilenceCheck()
  }

  private func timerRang() {
    takeLetters()
    // A timer that was set anew may still ring for its old time.
    guard let atMs = wakeAtMs, clock.nowMs >= atMs else { return setTimer(toMs: wakeAtMs) }
    wakeCore(atMs: atMs)
  }

  /// If the timer is late, an event can overtake it. The core gets its wake-ups
  /// first, each with its own time. So an action that waited is known to be old.
  private func wakeCore(untilMs ms: Double) {
    var last = -Double.infinity
    while let atMs = wakeAtMs, atMs <= ms, atMs > last {
      wakeCore(atMs: atMs)
      last = atMs
    }
  }

  private func wakeCore(atMs: Double) {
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
      runAction(action, gesture, atMs)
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
    silenceCheck = nil
    // The next report sets the check for silence again, so it must not wait.
    if inbox.callAtTheNext() { takeLettersSoon() }
  }
}
