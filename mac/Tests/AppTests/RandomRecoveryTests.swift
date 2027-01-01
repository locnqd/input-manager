import DeveloperKit
import Foundation
import InputCore
import Testing

@testable import Actions
@testable import InputManager
@testable import SettingsStorage

/// Thousands of made-up days: the Mac sleeps, users change, the permission, the
/// trackpads and the settings come and go, all in the middle of touches, and some
/// of it at once. The seeds are fixed, so each run is the same.
@MainActor struct RandomRecoveryTests {
  @Test(.timeLimit(.minutes(10)))
  func whateverHappensItRecovers() async throws {
    let days = ProcessInfo.processInfo.environment["RANDOM_DAYS"].flatMap(Int.init) ?? 10_000
    var counts: [String: Int] = [:]
    for first in stride(from: 0, to: days, by: 100) {
      let bench = await ModelBench.running(savesForSure: false)
      // On the other days the Host takes each report at once.
      bench.letsReportsWait = first % 200 == 0
      for seed in first..<min(first + 100, days) {
        let day = Day(seed: UInt64(seed), bench: bench)
        await day.pass()
        counts.merge(day.counts, uniquingKeysWith: +)
        guard day.faults.isEmpty else {
          Issue.record(
            "day \(seed): \(day.faults)\n\(day.diary.joined(separator: "\n"))\nThe log:\n\(bench.logLines.suffix(40).joined(separator: "\n"))"
          )
          return
        }
      }
      bench.model.shutDown()
      #expect(bench.scrolling.mostOpenAtOnce == 1)
    }
    print("\(days) days:", counts.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" })
  }
}

private struct Seeded: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

@MainActor
private final class Day {
  enum Event: CaseIterable {
    case sleep, wake, permission, notice, trackpad, otherTrackpad, user, silence
    case enabled, module, action, wheel, goodFile, brokenFile

    /// Who opens the panel or switches anything is at the Mac, so it is awake.
    var showsTheUser: Bool {
      switch self {
      case .sleep, .wake, .permission, .trackpad, .otherTrackpad, .user, .silence: false
      case .notice, .enabled, .module, .action, .wheel, .goodFile, .brokenFile: true
      }
    }
  }

  /// What is known about one of the two trackpads.
  private struct Trackpad {
    var fingers = 0
    var up: Float = 0
    /// A trackpad that says nothing at all since it was opened looks like one that
    /// nobody touches. Nothing can tell what comes next from a new touch.
    var hasReportedSinceNews = false
    /// Something happened since the latest touch began, so it must lead to
    /// nothing.
    var isSpoilt = true
  }

  private let bench: ModelBench
  private var random: Seeded
  private(set) var diary: [String] = []
  private(set) var faults: [String] = []
  private(set) var counts: [String: Int] = [:]

  private var nowMs: Double
  private var trackpads: [UInt64: Trackpad] = [1: Trackpad(), 2: Trackpad()]
  /// When the list of macOS shows what its notice told.
  private var listedAtMs: Double?
  private var startsSeen: Int
  /// Until when a tap that was fine may act: it waits for a second one.
  private var tapActsUntilMs = -Double.infinity
  private var isAllowed = true
  private var isAway = false
  private var isAsleep = false
  private var silences = 0
  private var inputsSeen: Int

  init(seed: UInt64, bench: ModelBench) {
    self.bench = bench
    random = Seeded(state: seed)
    nowMs = bench.clock.nowMs
    inputsSeen = bench.desktop.inputs.count
    startsSeen = bench.touches.timesStarted
  }

  func pass() async {
    bench.model.change { $0.fourFingerTaps(once: "new_tab", twice: "refresh_page") }
    bench.settleAll()
    for _ in 0..<Int.random(in: 3...10, using: &random) {
      touchForAWhile(on: UInt64.random(in: 1...2, using: &random))
      if oneIn(4) { pause() }
      if oneIn(8) { gestureAlone() }
    }
    calmDown()
    check("scrolling is free", bench.fingersScroll)
    await checkState()
    await recover()
  }

  private func oneIn(_ count: Int) -> Bool { Int.random(in: 0..<count, using: &random) == 0 }

  // MARK: What happens

  /// A swipe, a tap or something in between. An event can come at any moment, and
  /// so can a touch of the other trackpad.
  private func touchForAWhile(on trackpad: UInt64) {
    let count = [1, 2, 3, 4, 4, 4, 4, 5].randomElement(using: &random)!
    let steps = [Int.random(in: 1...14, using: &random), 11].randomElement(using: &random)!
    let speed = [0, 0.02, 0.02, 0.02, -0.02, 0.005].randomElement(using: &random)!
    let eventAt = Int.random(in: -steps...steps, using: &random)
    let other = 3 - trackpad
    for step in 0...steps {
      if oneIn(40) { touch(other, trackpads[other]!.fingers > 0 ? 0 : 4) }
      // Off the trackpad would be strange data, which is another matter.
      let up = trackpads[trackpad]!.fingers == 0 ? 0 : trackpads[trackpad]!.up + Float(speed)
      touch(trackpad, count, up: min(max(up, -0.35), 0.55))
      if step == eventAt { happen() }
      if oneIn(30) { happen() }
    }
    if !oneIn(5) {
      if count > 1 { touch(trackpad, count - 1) }
      touch(trackpad, 0)
      if oneIn(3) { happen() }
    }
  }

  /// A trackpad reports as long as it is touched, so both do if both are.
  private func touch(_ trackpad: UInt64, _ count: Int, up: Float? = nil) {
    if trackpads[trackpad]!.fingers == 0 { trackpads[trackpad]!.isSpoilt = false }
    if count == 0, trackpads[trackpad]!.fingers > 0, !trackpads[trackpad]!.isSpoilt {
      tapActsUntilMs = nowMs + 1500
    }
    trackpads[trackpad]!.fingers = count
    trackpads[trackpad]!.up = up ?? trackpads[trackpad]!.up
    pass(ms: 8)
    for (id, state) in trackpads where id == trackpad || state.fingers > 0 {
      bench.touch(state.fingers, atMs: nowMs, up: state.up, on: id)
      if bench.touches.heard.contains(id) { trackpads[id]!.hasReportedSinceNews = true }
    }
    look()
  }

  private func liftAll() {
    for id in trackpads.keys.sorted() { touch(id, 0) }
  }

  private func pause() {
    liftAll()
    notice()
    wait(ms: Double.random(in: 50...4000, using: &random))
  }

  /// Long enough for all that comes back by itself.
  private func calmDown() {
    liftAll()
    notice()
    wait(ms: 9000)
  }

  private func wait(ms: Double) {
    pass(ms: ms)
    look()
  }

  private func pass(ms: Double) {
    nowMs += ms
    if let listedAtMs, listedAtMs <= nowMs {
      letTimeRun(toMs: listedAtMs)
      bench.touches.catchUp()
      self.listedAtMs = nil
    }
    letTimeRun(toMs: nowMs)
    // The trackpads were opened anew, which ends every touch.
    if bench.touches.timesStarted > startsSeen { spoil() }
  }

  /// Whatever becomes due is done before the clock goes on. Otherwise an action
  /// would count as too late.
  private func letTimeRun(toMs ms: Double) {
    while let next = bench.clock.ringsAtMs, next < ms {
      bench.clock.advance(toMs: next)
      look()
    }
    bench.clock.advance(toMs: ms)
    bench.settle()
  }

  private func spoil() {
    startsSeen = bench.touches.timesStarted
    tapActsUntilMs = -.infinity
    for id in trackpads.keys {
      trackpads[id]!.hasReportedSinceNews = false
      if trackpads[id]!.fingers > 0 { trackpads[id]!.isSpoilt = true }
    }
  }

  /// Now and then several things at once, and the app has no time in between.
  private func happen() {
    let count = oneIn(4) ? Int.random(in: 2...3, using: &random) : 1
    var isNews = false
    for _ in 0..<count {
      var event = Event.allCases.randomElement(using: &random)!
      // Or most of the day nothing would run.
      if isAsleep, oneIn(2) { event = .wake }
      if isAway, oneIn(2) { event = .user }
      // Silence takes a while, so it is never at once with others.
      if count > 1, event == .silence { event = .notice }
      let wasNews = act(event)
      diary.append("\(nowMs) \(event)\(wasNews ? "" : ", no news")")
      counts["\(event)", default: 0] += 1
      isNews = isNews || wasNews
    }
    if count > 1 { counts["at once", default: 0] += 1 }
    bench.settleAll()
    if isNews {
      if trackpads.values.contains(where: { $0.fingers > 0 }) {
        counts["in a touch", default: 0] += 1
      }
      spoil()
      for id in trackpads.keys { trackpads[id]!.isSpoilt = true }
      check("scrolling is free after an event", bench.fingersScroll)
    }
    look()
  }

  /// Whether it ends all that was going on.
  private func act(_ event: Event) -> Bool {
    let isNews = carryOut(event)
    guard isAsleep, event.showsTheUser else { return isNews }
    isAsleep = false
    counts["woken by the user", default: 0] += 1
    return true
  }

  private func carryOut(_ event: Event) -> Bool {
    let (before, hadPermission) = (bench.model.settings, bench.model.hasPermission)
    switch event {
    case .sleep:
      bench.model.macFallsAsleep()
      isAsleep = true
      checkThatAllIsClosed()
      return true
    case .wake:
      bench.model.macWokeUp()
      isAsleep = false
      return true
    case .permission:
      isAllowed.toggle()
      bench.allow(isAllowed)
      // Without it macOS would not deliver anything to the tap.
      return false
    case .notice:
      bench.model.lookAgain()
    case .trackpad:
      let id = UInt64.random(in: 1...2, using: &random)
      plug(id, isThere: !bench.touches.there.contains(id))
      return false
    case .otherTrackpad:
      guard let id = bench.touches.there.sorted().randomElement(using: &random) else {
        return false
      }
      plug(id, isThere: true)
      return false
    case .user:
      isAway.toggle()
      bench.model.setAway(isAway)
      if isAway { checkThatAllIsClosed() }
      return true
    case .silence: return fallSilent()
    case .enabled: bench.model.change { $0.isEnabled.toggle() }
    case .module:
      let isOn = bench.model.panel.modules.first { $0.id == "trackpad" }?.isOn ?? true
      bench.model.change { $0.setModule(bench.entry("trackpad"), isOn: !isOn) }
    case .wheel:
      let isOn = Bool.random(using: &random)
      bench.model.change { $0.setModule(bench.entry("mouse"), isOn: isOn) }
    case .action:
      let action = ["new_tab", "refresh_page", "none"].randomElement(using: &random)!
      bench.model.change { $0.swipeUp(action) }
    case .goodFile:
      var settings = AppSettings(file: bench.model.settings.file)
      settings.swipeUp(["new_tab", "refresh_page"].randomElement(using: &random)!)
      settings.isEnabled = true
      write(settings)
      bench.model.lookAgain()
    case .brokenFile:
      try? Data("{".utf8).write(to: bench.folder.appending(path: "settings.json"))
      bench.model.lookAgain()
      return bench.model.hasPermission != hadPermission
    }
    return bench.model.settings != before || bench.model.hasPermission != hadPermission
  }

  private func plug(_ id: UInt64, isThere: Bool) {
    var isLate = Bool.random(using: &random)
    if trackpads[id]!.fingers > 0 {
      trackpads[id]!.isSpoilt = true
      // Until it is missing in the list, it counts as silent.
      if silences < 2 { silences += 1 } else { isLate = false }
    }
    bench.touches.plug(id, isThere: isThere, late: isLate)
    listedAtMs = isLate ? nowMs + Double.random(in: 0...2500, using: &random) : nil
    if isLate { counts["listed late", default: 0] += 1 }
  }

  private func fallSilent() -> Bool {
    bench.settleAll()
    let isSilent = trackpads.contains { $0.value.fingers > 0 && $0.value.hasReportedSinceNews }
    // The third one would switch the trackpad off.
    guard silences < 2, isSilent, listedAtMs == nil, !bench.touches.hasOthers else { return false }
    silences += 1
    wait(ms: 1100)
    bench.settleAll()
    check("scrolling is free after silence", bench.fingersScroll)
    return true
  }

  /// The user opens the panel. While the Mac sleeps, this is rare.
  private func notice() {
    guard !isAsleep || oneIn(4) else { return }
    bench.model.lookAgain()
    isAsleep = false
    bench.settleAll()
  }

  private func write(_ settings: AppSettings) {
    var file = SettingsFile(folder: bench.folder)
    file.makeSure = { _ in true }
    do { try file.replace(with: settings.file) } catch { faults.append("\(error)") }
  }

  /// One gesture with nothing around it leads to its action once, or to nothing
  /// if the app is not to run.
  private func gestureAlone() {
    calmDown()
    let id = UInt64.random(in: 1...2, using: &random)
    let runs = trackpadRuns && bench.touches.there.contains(id)
    let before = bench.desktop.inputs.count
    var action: String?
    let taps = Int.random(in: 0...2, using: &random)
    if taps == 0 {
      for step in 0...10 { touch(id, 4, up: Float(step) * 0.02) }
      touch(id, 3)
      touch(id, 0)
      action = bench.model.settings.swipeUp
    } else {
      for _ in 1...taps {
        for _ in 1...8 { touch(id, 4, up: 0) }
        touch(id, 3)
        touch(id, 0)
        wait(ms: 50)
      }
      action = taps == 1 ? "new_tab" : "refresh_page"
    }
    wait(ms: 1500)
    let expected = runs ? ["new_tab": newTab, "refresh_page": refresh][action ?? ""] ?? [] : []
    let inputs = Array(bench.desktop.inputs[before...])
    let what = taps == 0 ? "swipe" : "\(taps) taps"
    check("\(what) on \(id) lead to \(expected), but \(inputs)", inputs == expected)
    counts["gestures alone", default: 0] += 1
    if !expected.isEmpty { counts["of them with an action", default: 0] += 1 }
  }

  private let refresh: [Input] = [
    .key(Shortcut(15, .maskCommand), isDown: true), .key(Shortcut(15, .maskCommand), isDown: false),
  ]

  // MARK: What must hold

  private func check(_ what: String, _ holds: Bool) {
    if !holds { faults.append("\(nowMs): not so: \(what)") }
  }

  private func checkThatAllIsClosed() {
    check("all is closed", !bench.touches.isOpen && !bench.scrolling.isOpen)
  }

  /// No key stays down, and nothing comes from a touch that something spoilt.
  private func look() {
    bench.settleAll()
    if isAsleep || isAway { checkThatAllIsClosed() }
    let inputs = bench.desktop.inputs
    guard inputs.count > inputsSeen else { return }
    diary.append("\(nowMs) \(inputs[inputsSeen...])")
    check("nothing acts without the user", !isAsleep && !isAway)
    check(
      "a spoilt touch leads to nothing",
      bench.clock.nowMs <= tapActsUntilMs || trackpads.values.contains { !$0.isSpoilt })
    var down: Input?
    for input in inputs[inputsSeen...] {
      switch input {
      case .key(let key, let isDown):
        check("keys go down and up in turn", down == (isDown ? nil : .key(key, isDown: true)))
        down = isDown ? input : nil
      case .mouse(let button, let point, let modifiers, let isDown):
        let before = Input.mouse(button, at: point, modifiers: modifiers, isDown: true)
        check("buttons go down and up in turn", down == (isDown ? nil : before))
        down = isDown ? input : nil
      }
    }
    check("no key is down", down == nil)
    counts["actions", default: 0] += 1
    inputsSeen = inputs.count
  }

  /// Whether gestures are to work on the trackpads that are there.
  private var trackpadRuns: Bool {
    let settings = bench.model.settings
    let isOn = bench.model.entries.contains { $0.id == "trackpad" && settings.isOn($0) }
    return settings.isEnabled && isOn && isAllowed && !isAway && !isAsleep
      && bench.touches.isThere
  }

  private func checkState() async {
    let settings = bench.model.settings
    let modules = bench.model.entries.filter { settings.isOn($0) }.map(\.id)
    let runs = trackpadRuns
    check("touches are heard: \(runs)", bench.touches.isOpen == runs)
    let there = bench.touches.there
    check("all trackpads are open: \(there)", bench.touches.heard == (runs ? there : []))
    let needsGate =
      settings.isEnabled && isAllowed && !isAway && !isAsleep
      && (runs || modules.contains("mouse"))
    check("the tap is open: \(needsGate)", bench.scrolling.isOpen == needsGate)
    // While nobody sees the panel, the trackpad is not looked for.
    guard !isAway, !isAsleep else { return }
    let isBroken = {
      if case .broken = SettingsFile(folder: self.bench.folder).read() { true } else { false }
    }()
    await show("the right state") { panel in
      let state = panel.modules.first { $0.id == "trackpad" }?.state
      let expected =
        !modules.contains("trackpad")
        ? "Off"
        : !settings.isEnabled
          ? "Off, because Input Manager is off"
          : !self.isAllowed
            ? "Needs permission"
            : !self.bench.touches.isThere ? "No trackpad found" : "Running"
      return state == expected && panel.isEnabled == settings.isEnabled
        && panel.notices.count == (self.isAllowed ? 0 : 1) + (isBroken ? 1 : 0)
    }
  }

  /// All comes back, and nobody clicks on "Try again".
  private func recover() async {
    for id in trackpads.keys.sorted() { plug(id, isThere: true) }
    bench.allow(true)
    var settings = bench.model.settings
    settings.isEnabled = true
    settings.setModule(bench.entry("trackpad"), isOn: true)
    settings.swipeUp("new_tab")
    write(settings)
    // Only if it slept: waking up opens all trackpads anew, which would hide one
    // that was missed.
    if isAway { bench.model.setAway(false) }
    // macOS does not always tell.
    if isAsleep { if oneIn(2) { bench.model.macWokeUp() } else { bench.model.lookAgain() } }
    (isAllowed, isAway, isAsleep) = (true, false, false)
    calmDown()
    await checkState()
    await show("no notice") { $0.notices.isEmpty && $0.isActive }
    for id in trackpads.keys.sorted() {
      let before = bench.desktop.inputs.count
      for step in 0...10 { touch(id, 4, up: Float(step) * 0.02) }
      touch(id, 3)
      touch(id, 0)
      check("a swipe is held back", !bench.scrolling.send(.trackpadScroll(up: 5, isMomentum: true)))
      check("the next swipe works", Array(bench.desktop.inputs[before...]) == newTab)
      wait(ms: 2000)
    }
    // Faults of a day do not count for the next one.
    wait(ms: 61_000)
    check("scrolling is free at the end", bench.fingersScroll)
  }

  /// The panel hears of the state a moment later.
  private func show(_ what: String, _ isRight: (PanelContent) -> Bool) async {
    // What the panel shows by now may be right only because it is old.
    await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    for turn in 0..<300 {
      if isRight(bench.model.panel) { return }
      if turn < 50 { await Task.yield() } else { try? await Task.sleep(for: .milliseconds(5)) }
    }
    check("the panel shows \(what), but \(bench.model.panel)", false)
  }
}

extension AppSettings {
  fileprivate mutating func swipeUp(_ action: String) {
    file[section: "trackpad"][section: "four_finger_swipes"][section: "up"].set(
      "action", to: action)
  }
  fileprivate var swipeUp: String? {
    file[section: "trackpad"][section: "four_finger_swipes"][section: "up"].text("action")
  }
  fileprivate mutating func fourFingerTaps(once: String, twice: String) {
    for (count, action) in ["once": once, "twice": twice, "three_times": "none"] {
      file[section: "trackpad"][section: "four_finger_taps"][section: count].set(
        "action", to: action)
    }
    file[section: "trackpad"][section: "four_finger_taps"].set("on", to: true)
  }
}
