import Host
import InputCore
import Synchronization

/// Holds back scrolling during swipes and turns the wheel of a mouse around.
///
/// While it is open, each scroll event of the Mac waits for it. So the way of
/// an event through this folder (`ScrollWatcher.pass`) only reads two atomic
/// numbers and the clock. It never waits for the Host, the core or an action.
public final class ScrollGate: ScrollGating {
  private let orders = ScrollOrders()
  private let clock: any HostClock
  private let makeTap: @Sendable () -> any ScrollTap
  /// Nil while the gate is closed.
  private let watcher = Mutex<ScrollWatcher?>(nil)

  public init(
    clock: any HostClock = SystemClock(),
    makeTap: @escaping @Sendable () -> any ScrollTap = { SystemTap() }
  ) {
    self.clock = clock
    self.makeTap = makeTap
  }

  public func open(
    telling tell: @escaping @Sendable (ScrollGateNews) -> Void
  ) throws(ModuleProblem) {
    close()
    let new = ScrollWatcher(orders: orders, clock: clock, tap: makeTap(), tell: tell)
    guard new.start() else {
      throw ModuleProblem("macOS does not let Input Manager change scrolling")
    }
    watcher.withLock { $0 = new }
  }

  public func close() {
    let old = watcher.withLock { watcher in
      defer { watcher = nil }
      return watcher
    }
    old?.stop()
  }

  public func hold(_ block: ScrollBlock, untilMs: Double) {
    orders.hold(block, untilMs: untilMs, nowMs: clock.nowMs)
  }

  public func turnWheel(_ isTurned: Bool) {
    orders.turnWheel(isTurned)
  }
}
