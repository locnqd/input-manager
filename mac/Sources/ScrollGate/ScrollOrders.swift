import InputCore
import Synchronization

/// What has to be done with scroll events at the moment. The Host writes it,
/// the gate reads it for each event. Atomic numbers instead of a lock, so that
/// neither ever waits for the other.
final class ScrollOrders: Sendable {
  /// No block lasts longer, whatever it was told. The longest that the core
  /// can ask for is as long.
  static let longestMs = 5000.0

  /// What is held back and until when, in one number, so that both always
  /// belong together: the kind in the lowest two bits, and above them the end
  /// in microseconds. 0 holds back nothing.
  private let held = Atomic<UInt64>(0)
  private let wheelIsTurned = Atomic<Bool>(false)

  func hold(_ block: ScrollBlock, untilMs: Double, nowMs: Double) {
    let untilMs = min(untilMs, nowMs + Self.longestMs)
    guard block != .nothing, untilMs > max(nowMs, 0) else {
      return held.store(0, ordering: .releasing)
    }
    let kind: UInt64 = block == .everything ? 2 : 1
    held.store(UInt64(untilMs * 1000) << 2 | kind, ordering: .releasing)
  }

  func block(atMs nowMs: Double) -> ScrollBlock {
    let held = held.load(ordering: .acquiring)
    guard held != 0, nowMs * 1000 < Double(held >> 2) else { return .nothing }
    return held & 3 == 2 ? .everything : .momentum
  }

  func turnWheel(_ isTurned: Bool) { wheelIsTurned.store(isTurned, ordering: .releasing) }
  var turnsWheel: Bool { wheelIsTurned.load(ordering: .acquiring) }
}
