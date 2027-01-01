/// Keeps the rest of a touch from a core that did not see its beginning. To a
/// new core, two fingers that are left of five look like a touch of their own.
struct UnfinishedTouches {
  /// Trackpads report every 8 ms while they are touched, so after this time a
  /// touch is over even if its end was never reported. The core thinks so too.
  static let silenceMs = 1000.0
  /// A finger that is down so soon after the module started was there before.
  static let startsForMs = 500.0

  private struct Trackpad: Hashable {
    var module: Int
    var device: UInt64
  }

  private struct Touch {
    var lastReportMs: Double
    var isLeftOut: Bool
  }

  /// The trackpads with a finger on them.
  private var touches: [Trackpad: Touch] = [:]
  private var startedAtMs: [Int: Double] = [:]

  mutating func moduleStarted(_ module: Int, atMs: Double) {
    touches = touches.filter { $0.key.module != module }
    startedAtMs[module] = atMs
  }

  /// The next core is a new one: it must not see what is going on now.
  mutating func leaveOutAll() {
    for trackpad in touches.keys { touches[trackpad]?.isLeftOut = true }
  }

  /// Whether the core may see this report.
  mutating func lets(_ report: TouchReport, from module: Int) -> Bool {
    let trackpad = Trackpad(module: module, device: report.device)
    var touch = touches[trackpad]
    if let last = touch?.lastReportMs, report.atMs - last > Self.silenceMs { touch = nil }

    let startedAtMs = startedAtMs[module] ?? -.infinity
    let isLeftOut = touch?.isLeftOut ?? (report.atMs - startedAtMs < Self.startsForMs)
    let isTouched = report.fingers > 0
    touches[trackpad] = isTouched ? Touch(lastReportMs: report.atMs, isLeftOut: isLeftOut) : nil
    return !isLeftOut
  }
}
