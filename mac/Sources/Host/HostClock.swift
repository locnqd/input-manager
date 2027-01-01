import Dispatch

/// The one clock that every time in the app comes from. Tests put in their own.
public protocol HostClock: Sendable {
  var nowMs: Double { get }
  /// A timer that calls `ring` on `queue`. It starts out unset.
  func makeTimer(on queue: DispatchQueue, ring: @escaping @Sendable () -> Void) -> any HostTimer
}

public protocol HostTimer: AnyObject {
  /// Replaces the time set before. Nil switches the timer off.
  func set(toMs: Double?)
}

/// Milliseconds since the Mac started, without the time it slept.
public struct SystemClock: HostClock {
  public init() {}

  public var nowMs: Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
  }

  public func makeTimer(
    on queue: DispatchQueue, ring: @escaping @Sendable () -> Void
  ) -> any HostTimer {
    SystemTimer(on: queue, ring: ring)
  }
}

private final class SystemTimer: HostTimer {
  private let source: any DispatchSourceTimer

  init(on queue: DispatchQueue, ring: @escaping @Sendable () -> Void) {
    source = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
    source.setEventHandler(handler: ring)
    source.activate()
  }

  deinit {
    source.cancel()
  }

  func set(toMs: Double?) {
    guard let toMs else {
      source.schedule(deadline: .distantFuture)
      return
    }
    let time = DispatchTime(uptimeNanoseconds: UInt64(max(0, toMs) * 1_000_000))
    source.schedule(deadline: time, leeway: .milliseconds(1))
  }
}
