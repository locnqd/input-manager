/// Finds what only shows when a report is compared with those before it. What
/// stands in a single report is for the core to judge.
struct ReportCheck {
  enum Verdict {
    case good
    /// The touch it belongs to must lead to nothing.
    case strange
    /// One of a flood, which was called strange already.
    case tooMany
  }

  /// Trackpads send 125 in a second. If the app was held up, those of a whole
  /// second can come at once.
  static let mostInASecond = 500

  private var latestSeconds = -Double.infinity
  private var secondBeganAtMs = -Double.infinity
  private var inThisSecond = 0

  mutating func weigh(_ raw: RawTouch, isTouched: Bool, nowMs: Double) -> Verdict {
    if !(0..<1000).contains(nowMs - secondBeganAtMs) {
      secondBeganAtMs = nowMs
      inThisSecond = 0
    }
    inThisSecond += 1
    if inThisSecond > Self.mostInASecond {
      return inThisSecond == Self.mostInASecond + 1 ? .strange : .tooMany
    }
    guard raw.seconds.isFinite else { return .strange }
    // Between two touches, a trackpad may start its clock anew.
    let runsBackwards = isTouched && raw.seconds < latestSeconds
    latestSeconds = raw.seconds
    return runsBackwards ? .strange : .good
  }
}
