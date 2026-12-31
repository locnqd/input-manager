import CoreGraphics
import Host
import InputCore
import Synchronization

/// Watches the scroll events from one opening of the gate to its closing.
public final class ScrollWatcher: Sendable {
  /// If macOS switches the tap off this often within a minute, the gate gives
  /// up: scrolling that stutters is worse than scrolling that is not changed.
  static let mostSwitchedOff = 3
  static let switchedOffCountsForMs = 60_000.0

  private let orders: ScrollOrders
  private let clock: any HostClock
  private let tap: any ScrollTap
  private let tell: @Sendable (ScrollGateNews) -> Void
  private let isOver = Atomic<Bool>(false)
  /// Only the thread of the tap uses it, so nobody ever waits for it.
  private let switchedOffAtMs = Mutex<[Double]>([])

  init(
    orders: ScrollOrders, clock: any HostClock, tap: any ScrollTap,
    tell: @escaping @Sendable (ScrollGateNews) -> Void
  ) {
    self.orders = orders
    self.clock = clock
    self.tap = tap
    self.tell = tell
  }

  func start() -> Bool { tap.open(for: self) }

  func stop() {
    // First, or else the news of the switching off would switch it on again.
    isOver.store(true, ordering: .sequentiallyConsistent)
    tap.close()
  }

  /// What macOS calls for each scroll event. `info` is the watcher.
  public static let callback: CGEventTapCallBack = { _, type, event, info in
    guard let info else { return Unmanaged.passUnretained(event) }
    let watcher = Unmanaged<ScrollWatcher>.fromOpaque(info).takeUnretainedValue()
    switch type {
    case .scrollWheel:
      return watcher.pass(event) ? Unmanaged.passUnretained(event) : nil
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      watcher.wasSwitchedOff()
    default:
      break
    }
    return Unmanaged.passUnretained(event)
  }

  /// False if the event must not reach the apps. All scrolling of the Mac waits
  /// for this function: nothing in it may take a lock, log or allocate.
  private func pass(_ event: CGEvent) -> Bool {
    // Trackpads scroll continuously, and so does a Magic Mouse. A wheel moves
    // in steps.
    if event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 {
      switch orders.block(atMs: clock.nowMs) {
      case .nothing: return true
      case .momentum: return event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
      case .everything: return false
      }
    }
    if orders.turnsWheel { event.turnWheel() }
    return true
  }

  /// Scrolling does not go through the gate now, so there is time.
  private func wasSwitchedOff() {
    guard !isOver.load(ordering: .sequentiallyConsistent) else { return }
    let now = clock.nowMs
    let count = switchedOffAtMs.withLock { times in
      times.removeAll { now - $0 > Self.switchedOffCountsForMs }
      times.append(now)
      return times.count
    }
    if count < Self.mostSwitchedOff, tap.switchOn() { return tell(.switchedOnAgain(count: count)) }
    stop()
    tell(.gaveUp(ModuleProblem("macOS stopped it from changing scrolling")))
  }
}
