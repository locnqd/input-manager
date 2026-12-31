import Dispatch
import Host
import Synchronization

/// A clock that only moves when it is told to: hours pass in no time, and every
/// run is the same. For one Host at a time.
public final class ManualClock: HostClock {
  private struct State {
    var nowMs = 0.0
    var ringsAtMs: Double?
    var ring: (@Sendable () -> Void)?
    var queue: DispatchQueue?
  }

  private let state = Mutex(State())

  public init(startingAtMs ms: Double = 0) { state.withLock { $0.nowMs = ms } }

  public var nowMs: Double { state.withLock { $0.nowMs } }
  /// When the timer rings next. Nil if none is set.
  public var ringsAtMs: Double? { state.withLock { $0.ringsAtMs } }

  /// Lets the time run to `ms`, with every wake-up on the way.
  public func advance(toMs ms: Double) {
    while let (queue, ring) = nextRing(untilMs: ms) { queue.sync(execute: ring) }
    state.withLock { $0.nowMs = max($0.nowMs, ms) }
  }

  /// The same, but nobody is woken up, as if the Host hung.
  public func jump(toMs ms: Double) { state.withLock { $0.nowMs = max($0.nowMs, ms) } }

  private func nextRing(untilMs ms: Double) -> (DispatchQueue, @Sendable () -> Void)? {
    state.withLock { state in
      guard let at = state.ringsAtMs, at <= ms, let queue = state.queue, let ring = state.ring
      else { return nil }
      state.ringsAtMs = nil
      state.nowMs = max(state.nowMs, at)
      return (queue, ring)
    }
  }

  public func makeTimer(
    on queue: DispatchQueue, ring: @escaping @Sendable () -> Void
  ) -> any HostTimer {
    state.withLock {
      $0.queue = queue
      $0.ring = ring
    }
    return Timer(clock: self)
  }

  private final class Timer: HostTimer {
    let clock: ManualClock
    init(clock: ManualClock) { self.clock = clock }
    deinit { set(toMs: nil) }
    func set(toMs ms: Double?) { clock.state.withLock { $0.ringsAtMs = ms } }
  }
}
