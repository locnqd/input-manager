import DeveloperKit
import InputCore
import Synchronization

@testable import Host

/// A Host with made-up touches and a made-up clock. Its actions are only
/// written down.
final class Bench: Sendable {
  static var settings: Settings {
    var settings = GestureCore.defaultSettings
    settings.three_finger_taps = TapGroup(
      enabled: true, once: .searchGoogle, twice: .none, three_times: .none)
    settings.four_finger_taps = TapGroup(
      enabled: true, once: .copy, twice: .refreshPage, three_times: .none)
    settings.four_finger_swipes = SwipeGroup(enabled: true, up: .newTab, down: .none)
    return settings
  }

  let clock = ManualClock()
  let player = PlayedTouches.Player()
  let host: Host
  private let seen: Seen

  private final class Seen: Sendable {
    let actions = Mutex<[String]>([])
    let dueAtMs = Mutex<[Double]>([])
    let timesDropped = Mutex(0)
    let status = Mutex<HostStatus?>(nil)
    let questions = Mutex<[String]>([])
  }

  init(failure: Failure = Failure()) {
    let seen = Seen()
    self.seen = seen
    host = Host(
      clock: clock,
      makeCore: {
        FragileCore(try GestureCore(settings: Bench.settings), failure) { question in
          seen.questions.withLock { $0.append(question) }
        }
      },
      runAction: { action, gesture, dueAtMs in
        seen.actions.withLock { $0.append("\(gesture) -> \(action.name ?? "unknown")") }
        seen.dueAtMs.withLock { $0.append(dueAtMs) }
      },
      dropActions: { seen.timesDropped.withLock { $0 += 1 } },
      statusChanged: { status in seen.status.withLock { $0 = status } })
  }

  static func running(failure: Failure = Failure()) async -> Bench {
    let bench = Bench(failure: failure)
    await bench.host.register(PlayedTouches(player: bench.player))
    await bench.host.setEnabled(true)
    return bench
  }

  /// As if the user had changed a setting.
  func change(to settings: Settings = Bench.settings) {
    host.change(
      to: HostSettings(isEnabled: true, makeCore: { try GestureCore(settings: settings) }))
    host.settle()
  }

  var actions: [String] {
    get { seen.actions.withLock { $0 } }
    set { seen.actions.withLock { $0 = newValue } }
  }
  /// When each of the actions was due.
  var dueAtMs: [Double] { seen.dueAtMs.withLock { $0 } }
  var timesDropped: Int { seen.timesDropped.withLock { $0 } }
  /// Everything that the core was asked.
  var questions: [String] { seen.questions.withLock { $0 } }
  var status: HostStatus? { seen.status.withLock { $0 } }

  func report(fingers: Int, atMs: Double, device: UInt64 = 1, up: Float = 0) -> TouchReport {
    TouchReport(
      atMs: atMs, device: device, fingers: Int32(fingers),
      points: (0..<fingers).map { Point(x: 0.3 + Float($0) * 0.1, y: 0.4 + up) })
  }

  func touch(fingers: Int, atMs: Double, device: UInt64 = 1, up: Float = 0) {
    clock.advance(toMs: atMs)
    player.touch(report(fingers: fingers, atMs: atMs, device: device, up: up))
    host.settle()
  }

  /// Ends 72 ms after it began.
  func tap(fingers: Int, atMs: Double, device: UInt64 = 1) {
    touch(fingers: fingers, atMs: atMs, device: device)
    touch(fingers: fingers, atMs: atMs + 32, device: device)
    touch(fingers: fingers - 1, atMs: atMs + 64, device: device)
    touch(fingers: 0, atMs: atMs + 72, device: device)
  }

  /// Ends 96 ms after it began.
  func swipeUp(fingers: Int, atMs: Double) {
    for step in 0...10 {
      touch(fingers: fingers, atMs: atMs + Double(step) * 8, up: Float(step) * 0.02)
    }
    touch(fingers: 1, atMs: atMs + 88, up: 0.2)
    touch(fingers: 0, atMs: atMs + 96)
  }
}

/// Makes the core fail at its next question.
final class Failure: Sendable {
  private let due = Mutex(false)
  /// What comes in just then.
  let meanwhile = Mutex<(@Sendable () -> Void)?>(nil)
  var isDue: Bool {
    get { due.withLock { $0 } }
    set { due.withLock { $0 = newValue } }
  }
}

final class FragileCore: Recognizer {
  private let core: GestureCore
  private let failure: Failure
  private let asked: (String) -> Void

  init(_ core: GestureCore, _ failure: Failure, asked: @escaping (String) -> Void) {
    self.core = core
    self.failure = failure
    self.asked = asked
  }

  func touch(
    atMs: Double, device: UInt64, fingers: Int32, points: [Point]
  ) throws -> [Command] {
    asked("touch \(atMs) \(device) \(fingers) \(points)")
    try failIfDue()
    return try core.touch(atMs: atMs, device: device, fingers: fingers, points: points)
  }

  func wake(atMs: Double) throws -> [Command] {
    asked("wake \(atMs)")
    try failIfDue()
    return try core.wake(atMs: atMs)
  }

  private func failIfDue() throws {
    guard failure.isDue else { return }
    failure.isDue = false
    failure.meanwhile.withLock { $0 }?()
    throw GestureCore.Failure.broken
  }
}

/// Has no device until `isThere`.
final class LateModule: Module {
  final class Device: Sendable {
    let isThere = Mutex(false)
    let timesTried = Mutex(0)
  }

  let id = "late"
  let title = "Late"
  private let device: Device
  init(_ device: Device) { self.device = device }

  func start(sending _: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem) {
    device.timesTried.withLock { $0 += 1 }
    guard device.isThere.withLock({ $0 }) else { throw ModuleProblem("No device") }
  }
  func stop() {}
}

final class BrokenModule: Module {
  let id = "broken"
  let title = "Broken"
  func start(sending _: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem) {
    throw ModuleProblem("No device")
  }
  func stop() {}
}

struct Send: Sendable {
  let send: @Sendable (ModuleEvent) -> Void
}

/// Hands out the way to the Host at each start.
final class LeakyModule: Module {
  let id = "leaky"
  let title = "Leaky"
  private let started: (Send) -> Void
  init(started: @escaping (Send) -> Void) { self.started = started }
  func start(sending send: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem) {
    started(Send(send: send))
  }
  func stop() {}
}
