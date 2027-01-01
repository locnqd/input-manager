import Foundation
import Host
import ScrollGate

/// A second program that holds back scrolling with the real tap and is then
/// killed, as when the app is forced to quit in the middle of a swipe.
struct HoldingChild {
  static let mode = "hold-scrolling"
  private static let ready = "holding"
  /// It lets go by itself after this, so being free earlier shows that killing
  /// it was enough.
  static let holdsForMs = 4500.0

  private let process: Process
  private let holdsUntilMs: Double

  /// What the second program does. It never lasts longer than the holding.
  static func run() -> Never {
    let gate = ScrollGate()
    do {
      try gate.open { _ in }
    } catch {
      print("failed: \(error.message)")
      exit(1)
    }
    gate.hold(.everything, untilMs: SystemClock().nowMs + holdsForMs)
    print(ready)
    Thread.sleep(forTimeInterval: holdsForMs / 1000)
    gate.close()
    exit(0)
  }

  /// Returns when it holds back scrolling. Nil if it cannot.
  init?() {
    guard let program = Bundle.main.executableURL else { return nil }
    let process = Process()
    let output = Pipe()
    process.executableURL = program
    process.arguments = [Self.mode]
    process.standardOutput = output
    let startedAtMs = SystemClock().nowMs
    guard (try? process.run()) != nil else { return nil }
    let said = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
    guard said.hasPrefix(Self.ready) else {
      Self.end(process)
      return nil
    }
    self.process = process
    holdsUntilMs = startedAtMs + Self.holdsForMs
  }

  func kill() {
    Self.end(process)
  }

  /// Whether it would still hold back scrolling, had it not been killed.
  var wouldStillHold: Bool { SystemClock().nowMs < holdsUntilMs }

  private static func end(_ process: Process) {
    Darwin.kill(process.processIdentifier, SIGKILL)
    process.waitUntilExit()
  }
}
