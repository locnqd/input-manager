import DeveloperKit
import Foundation
import InputCore
import Testing

@testable import Actions
@testable import InputManager
@testable import SettingsStorage

/// Thousands of made-up days: the Mac sleeps, users change, the permission, the
/// trackpad and the settings come and go, all in the middle of touches. The
/// seeds are fixed, so each run is the same.
@MainActor struct RandomRecoveryTests {
  @Test(.timeLimit(.minutes(10)))
  func whateverHappensItRecovers() async throws {
    let days = ProcessInfo.processInfo.environment["RANDOM_DAYS"].flatMap(Int.init) ?? 10_000
    var counts: [String: Int] = [:]
    for first in stride(from: 0, to: days, by: 100) {
      let bench = await ModelBench.running(savesForSure: false)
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
      try FileManager.default.removeItem(at: bench.folder)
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
  }

  private let bench: ModelBench
  private var random: Seeded
  private(set) var diary: [String] = []
  private(set) var faults: [String] = []
  private(set) var counts: [String: Int] = [:]

  private var nowMs: Double
  private var fingers = 0
  private var up: Float = 0
  private var isAllowed = true
  private var isAway = false
  private var silences = 0
  /// A trackpad that says nothing at all since it was opened looks like one that
  /// nobody touches. Nothing can tell what comes next from a new touch.
  private var hasReportedSinceNews = false
  /// Something happened since the latest touch began, so it must lead to
  /// nothing.
  private var isSpoilt = false
  private var inputsSeen: Int

  init(seed: UInt64, bench: ModelBench) {
    self.bench = bench
    random = Seeded(state: seed)
    nowMs = bench.clock.nowMs
    inputsSeen = bench.desktop.inputs.count
  }

  func pass() async {
    for _ in 0..<Int.random(in: 3...10, using: &random) {
      touchForAWhile()
      if Int.random(in: 0..<4, using: &random) == 0 { pause() }
    }
    lift()
    notice()
    wait(ms: 6000)
    check("scrolling is free", bench.fingersScroll)
    await checkState()
    await recover()
  }

  // MARK: What happens

  /// A swipe, a tap or something in between. An event can come at any moment.
  private func touchForAWhile() {
    let count = [1, 2, 3, 4, 4, 4, 4, 5].randomElement(using: &random)!
    let steps = [Int.random(in: 1...14, using: &random), 11].randomElement(using: &random)!
    let speed = [0, 0.02, 0.02, 0.02, -0.02, 0.005].randomElement(using: &random)!
    let eventAt = Int.random(in: -steps...steps, using: &random)
    if fingers == 0 { (up, isSpoilt) = (0, false) }
    for step in 0...steps {
      touch(count)
      // Off the trackpad would be strange data, which is another matter.
      up = min(max(up + Float(speed), -0.35), 0.55)
      if step == eventAt { happen() }
      if Int.random(in: 0..<30, using: &random) == 0 { happen() }
    }
    if Int.random(in: 0..<5, using: &random) > 0 {
      if count > 1 { touch(count - 1) }
      lift()
      if Int.random(in: 0..<3, using: &random) == 0 { happen() }
    }
  }

  private func touch(_ count: Int) {
    fingers = count
    nowMs += 8
    bench.touch(count, atMs: nowMs, up: up)
    hasReportedSinceNews = true
    look()
  }

  private func lift() {
    touch(0)
  }

  private func pause() {
    lift()
    notice()
    wait(ms: Double.random(in: 50...4000, using: &random))
  }

  private func wait(ms: Double) {
    nowMs += ms
    bench.clock.advance(toMs: nowMs)
    look()
  }

  private func happen() {
    let event = Event.allCases.randomElement(using: &random)!
    let (before, hadPermission) = (bench.model.settings, bench.model.hasPermission)
    var isNews = true
    switch event {
    case .sleep:
      bench.model.macFallsAsleep()
      check("scrolling is free before sleep", bench.fingersScroll)
    case .wake: bench.model.macWokeUp()
    case .permission:
      isAllowed.toggle()
      bench.allow(isAllowed)
      // Without it macOS would not deliver anything to the tap.
      isNews = false
    case .notice:
      notice()
      isNews = bench.model.hasPermission != hadPermission
    case .trackpad: bench.touches.plug(isThere: !bench.touches.isThere)
    case .otherTrackpad: bench.touches.plug(isThere: bench.touches.isThere)
    case .user:
      isAway.toggle()
      bench.model.setAway(isAway)
      if isAway { check("all is closed for another user", !bench.scrolling.isOpen) }
    case .silence:
      // The third one would switch the trackpad off.
      guard silences < 2, fingers > 0, hasReportedSinceNews else { return }
      silences += 1
      wait(ms: 1100)
      bench.settleAll()
      check("scrolling is free after silence", bench.fingersScroll)
    case .enabled: bench.model.change { $0.isEnabled.toggle() }
    case .module:
      let isOn = bench.model.panel.modules.first { $0.id == "trackpad" }?.isOn ?? true
      bench.model.change { $0.setModule("trackpad", isOn: !isOn) }
    case .wheel: bench.model.change { $0.setModule("mouse", isOn: Bool.random(using: &random)) }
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
      isNews = bench.model.hasPermission != hadPermission
    }
    if [.enabled, .module, .wheel, .action, .goodFile].contains(event) {
      isNews = bench.model.settings != before || bench.model.hasPermission != hadPermission
    }
    bench.settleAll()
    diary.append("\(nowMs) \(event)\(isNews ? "" : ", no news")")
    counts["\(event)", default: 0] += 1
    if isNews {
      if fingers > 0 { counts["in a touch", default: 0] += 1 }
      isSpoilt = true
      hasReportedSinceNews = false
      check("scrolling is free after \(event)", bench.fingersScroll)
    }
    look()
  }

  private func notice() {
    bench.model.lookAgain()
    bench.settleAll()
  }

  private func write(_ settings: AppSettings) {
    var file = SettingsFile(folder: bench.folder)
    file.makeSure = { _ in true }
    do { try file.replace(with: settings.file) } catch { faults.append("\(error)") }
  }

  // MARK: What must hold

  private func check(_ what: String, _ holds: Bool) {
    if !holds { faults.append("\(nowMs): not so: \(what)") }
  }

  /// No key stays down, and nothing comes from a touch that something spoilt.
  private func look() {
    bench.settleAll()
    let inputs = bench.desktop.inputs
    guard inputs.count > inputsSeen else { return }
    diary.append("\(nowMs) \(inputs[inputsSeen...])")
    check("a spoilt touch leads to nothing", !isSpoilt)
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

  private func checkState() async {
    let settings = bench.model.settings
    let modules = bench.model.entries.filter { settings.isOn($0) }.map(\.id)
    let isOn = settings.isEnabled && isAllowed && modules.contains("trackpad")
    let runs = isOn && bench.touches.isThere && !isAway
    check("touches are heard: \(runs)", bench.touches.isOpen == runs)
    let needsGate =
      settings.isEnabled && isAllowed && !isAway && (runs || modules.contains("mouse"))
    check("the tap is open: \(needsGate)", bench.scrolling.isOpen == needsGate)
    // While nobody sees the panel, the trackpad is not looked for.
    guard !isAway else { return }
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
    if isAway { bench.model.setAway(false) }
    bench.allow(true)
    bench.touches.plug(isThere: true)
    var settings = bench.model.settings
    settings.isEnabled = true
    settings.setModule("trackpad", isOn: true)
    settings.swipeUp("new_tab")
    write(settings)
    bench.model.macWokeUp()
    notice()
    (isAllowed, isAway) = (true, false)
    wait(ms: 6000)
    await checkState()
    await show("no notice") { $0.notices.isEmpty && $0.isActive }
    isSpoilt = false
    let before = bench.desktop.inputs.count
    bench.swipeUp(atMs: nowMs + 8)
    nowMs += 96
    check("a swipe is held back", !bench.scrolling.send(.trackpadScroll(up: 5, isMomentum: true)))
    look()
    check("the next swipe works", Array(bench.desktop.inputs[before...]) == newTab)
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
}
