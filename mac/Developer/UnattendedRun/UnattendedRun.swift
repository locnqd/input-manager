import Actions
import AppKit
import ApplicationServices
import DeveloperKit
import Host
import InputCore
import TrackpadModule

import class Host.Host  // Foundation has a Host too.

/// The whole app but for its menu and the real trackpad.
struct UnattendedRun: Sendable {
  /// The Host leaves out fingers that are down right after the start.
  private static let startsForMs = 600

  let recording: Recording
  let desktop: GuardedDesktop
  private let actions: ActionQueue
  private let host: Host
  private let trackpad = MadeUpTrackpad.Player()
  private let clock = SystemClock()

  init(
    _ recording: Recording, on real: any Desktop = MacDesktop(), shortcuts: [Gesture: Shortcut],
    settings: Settings, obstacle: @escaping @Sendable () -> String?
  ) async {
    self.recording = recording
    desktop = GuardedDesktop(real, obstacle: obstacle)
    var choices = ActionSettings()
    choices.customShortcuts = shortcuts
    let forCore = choices.forCore(settings)
    let actions = ActionQueue(desktop: desktop, settings: choices)
    self.actions = actions
    host = Host(
      makeCore: { try GestureCore(settings: forCore) },
      runAction: { actions.run($0, for: $1, dueAtMs: $2) },
      dropActions: { actions.dropWaiting() },
      log: { print("  \($0)") })
    await host.register(TrackpadModule(source: MadeUpTrackpad(player: trackpad)))
    await host.setEnabled(true)
    try? await Task.sleep(for: .milliseconds(Self.startsForMs))
  }

  /// Plays the touches of one prompt as fast as they were made. Returns when
  /// its last finger was up, in the time of the Host.
  func play(prompt: Int) async throws -> Double {
    let frames = recording.frames.filter { $0.prompt.number == prompt }
    guard let first = frames.first?.touch.atMs else { return clock.nowMs }
    let begin = clock.nowMs + 20
    for frame in frames {
      let waitMs = begin + frame.touch.atMs - first - clock.nowMs
      if waitMs > 0 { try await Task.sleep(for: .milliseconds(waitMs), tolerance: .zero) }
      trackpad.touch(frame.touch)
    }
    return clock.nowMs
  }

  func end() {
    host.shutDown()
    actions.finish()
  }
}

// MARK: - The two runs

/// Each returns what went wrong, or nil.
extension UnattendedRun {
  /// Shows that nothing is pressed while TextEdit is not in front. Even if the
  /// guard failed, only a key without a meaning would go out.
  static func testGuard(_ recording: Recording, _ ending: Ending) async -> String? {
    guard TestWindow.running == nil else { return "TextEdit is running" }
    let window = TestWindow(file: URL(filePath: "/nowhere"))
    var settings = Step.settings
    settings.four_finger_taps.once = .customShortcut
    let gestures: [Gesture] = [3, 4].map { .tap(fingers: $0, count: 1) }
    let run = await UnattendedRun(
      recording, shortcuts: Dictionary(uniqueKeysWithValues: gestures.map { ($0, Step.harmless) }),
      settings: settings, obstacle: window.obstacle)
    ending.add(run.end)

    for prompt in 1...3 { _ = try? await run.play(prompt: prompt) }
    try? await Task.sleep(for: .milliseconds(500))
    print("held back because: \(run.desktop.stoppedBecause ?? "nothing")")
    print("keys let through: \(run.desktop.pressed.count)")
    guard run.desktop.pressed.isEmpty else { return "the guard let a key through" }
    return run.desktop.stoppedBecause == nil ? "no gesture arrived" : nil
  }

  /// Presses real keys, in the test window only.
  static func live(
    _ recording: Recording, _ ending: Ending, withClipboard: Bool
  ) async throws -> String? {
    guard AXIsProcessTrusted() else { return "the permission is missing" }
    var usesClipboard = false
    if withClipboard {
      if let keeper = ClipboardKeeper() {
        usesClipboard = true
        ending.add { print("clipboard: \(keeper.giveBack(unlessNewerThan: Step.typed))") }
      } else {
        print("clipboard: not used, because it might not be given back completely")
      }
    }
    guard let window = try await TestWindow.open() else {
      return "TextEdit is running, and may hold somebody's document"
    }
    ending.add(window.close)
    try await Task.sleep(for: .seconds(3))
    if let obstacle = window.obstacle() { return obstacle }
    guard window.text == "" else { return "the test window is not empty" }

    let run = await UnattendedRun(
      recording, shortcuts: Step.shortcuts, settings: Step.settings, obstacle: window.obstacle)
    ending.add(run.end)
    for step in Step.all where usesClipboard || !step.usesClipboard {
      if let problem = try await run.take(step, in: window) { return problem }
    }
    return nil
  }

  private func take(_ step: Step, in window: TestWindow) async throws -> String? {
    let before = desktop.pressed.count
    let liftedAtMs = try await play(prompt: step.prompt)
    try await Task.sleep(for: .milliseconds(800))
    if let reason = desktop.stoppedBecause { return reason }

    print("step \(step.prompt): \(step.does)")
    for pressed in desktop.pressed[before...] {
      guard case .key(let shortcut, let isDown) = pressed.input else { continue }
      let ms = (pressed.atMs - liftedAtMs).formatted(.number.precision(.fractionLength(1)))
      print("  key \(shortcut.keyCode) \(isDown ? "down" : "up") \(ms) ms after the last finger")
    }
    return window.text == step.expects ? nil : "step \(step.prompt) left the wrong text"
  }
}
