/// Turns the time of a trackpad into the time of the Host.
///
/// A trackpad has a clock of its own. It can be minutes away from that of the
/// Mac, and loses about 2 ms each second. Within one touch its times are the
/// better ones: they do not depend on how long a report was on its way. So both
/// clocks are lined up when a touch starts, and then left alone.
struct TrackpadClock {
  /// How far apart they may be when a touch starts, and during one.
  static let mostAtStartMs = 20.0
  static let mostDuringTouchMs = 1000.0

  private var aheadMs: Double?

  mutating func hostTime(
    ofSeconds seconds: Double, arrivingAtMs nowMs: Double, startsTouch: Bool
  ) -> Double {
    let ownMs = seconds * 1000
    guard ownMs.isFinite else { return nowMs }
    let onItsWayMs = aheadMs.map { nowMs - (ownMs + $0) }
    let most = startsTouch ? Self.mostAtStartMs : Self.mostDuringTouchMs
    // A report cannot arrive before it was made: then too, line them up anew.
    if let onItsWayMs, let aheadMs, (0...most).contains(onItsWayMs) {
      return ownMs + aheadMs
    }
    aheadMs = nowMs - ownMs
    return nowMs
  }
}
