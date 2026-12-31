/// Turns the time of a trackpad into the time of the Host.
///
/// A trackpad has a clock of its own. It can be minutes away from that of the
/// Mac, and loses about 2 ms each second. Within one touch its times are the
/// better ones: they do not depend on how long a report was on its way. So both
/// clocks are lined up when a touch starts, and then left alone. If just the
/// first report was late, the others then seem to come from the near future.
/// That is better than a touch that looks shorter than it was.
struct TrackpadClock {
  /// How late a report may seem when a touch starts. A report that seems early
  /// shows that the clocks were lined up too late.
  static let believableAtStartMs = 0.0...20
  static let believableDuringTouchMs = -1000.0...1000

  private var aheadMs: Double?

  mutating func hostTime(
    ofSeconds seconds: Double, arrivingAtMs nowMs: Double, startsTouch: Bool
  ) -> Double {
    let ownMs = seconds * 1000
    guard ownMs.isFinite else { return nowMs }
    let onItsWayMs = aheadMs.map { nowMs - (ownMs + $0) }
    let believable = startsTouch ? Self.believableAtStartMs : Self.believableDuringTouchMs
    if let onItsWayMs, let aheadMs, believable.contains(onItsWayMs) {
      return ownMs + aheadMs
    }
    aheadMs = nowMs - ownMs
    return nowMs
  }
}
