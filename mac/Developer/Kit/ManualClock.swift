import Dispatch
import Host
import Synchronization

/// A clock that only moves when it is told to: hours pass in no time, and every
/// run is the same.
public final class ManualClock: HostClock {
  private struct Alarm {
    var atMs: Double?
    let queue: DispatchQueue
    let ring: @Sendable () -> Void
  }

  private struct State {
    var nowMs = 0.0
    var alarms: [Int: Alarm] = [:]
    var timersMade = 0
  }

  private let state = Mutex(State())

  public init(startingAtMs ms: Double = 0) { state.withLock { $0.nowMs = ms } }

  public var nowMs: Double { state.withLock { $0.nowMs } }
  /// When the next timer rings. Nil if none is set.
  public var ringsAtMs: Double? { state.withLock { $0.alarms.values.compactMap(\.atMs).min() } }

  /// Lets the time run to `ms`, with every wake-up on the way.
  public func advance(toMs ms: Double) {
    while let (queue, ring) = nextRing(untilMs: ms) { queue.sync(execute: ring) }
    jump(toMs: ms)
  }

  /// Lets the time pass while every timer is late.
  public func jump(toMs ms: Double) { state.withLock { $0.nowMs = max($0.nowMs, ms) } }

  private func nextRing(untilMs ms: Double) -> (DispatchQueue, @Sendable () -> Void)? {
    state.withLock { state in
      let next = state.alarms.min { ($0.value.atMs ?? .infinity) < ($1.value.atMs ?? .infinity) }
      guard let (id, alarm) = next, let at = alarm.atMs, at <= ms else { return nil }
      state.alarms[id]?.atMs = nil
      state.nowMs = max(state.nowMs, at)
      return (alarm.queue, alarm.ring)
    }
  }

  public func makeTimer(
    on queue: DispatchQueue, ring: @escaping @Sendable () -> Void
  ) -> any HostTimer {
    state.withLock { state in
      state.timersMade += 1
      state.alarms[state.timersMade] = Alarm(queue: queue, ring: ring)
      return Timer(clock: self, id: state.timersMade)
    }
  }

  private final class Timer: HostTimer {
    let clock: ManualClock
    let id: Int
    init(clock: ManualClock, id: Int) { (self.clock, self.id) = (clock, id) }
    deinit { clock.state.withLock { $0.alarms[id] = nil } }
    func set(toMs ms: Double?) { clock.state.withLock { $0.alarms[id]?.atMs = ms } }
  }
}
