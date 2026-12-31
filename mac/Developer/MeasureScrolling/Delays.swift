import CoreGraphics
import DeveloperKit
import Foundation
import Host
import InputCore
import ScrollGate
import Synchronization

/// How long each scroll event of one run was in the gate.
final class Delays: Sendable {
  private static let events = 10_000

  /// It fails above these. An action waits for 180 ms, so the worst is above
  /// the limit if one event waited for one. The second catches a shorter wait
  /// that happens again and again. A busy machine adds far less by itself.
  private static let mostMedianMs = 0.1
  private static let most999Ms = 10.0
  private static let mostWorstMs = 90.0

  private let name: String
  private let sortedMs = Mutex<[Double]>([])

  init(_ name: String) { self.name = name }

  /// Sends the events on a thread like that of the real tap, about ten in each
  /// millisecond. **The calling thread hangs meanwhile.** False if the events
  /// are not through after `mostMs`.
  func measure(through scrolling: MadeUpTap.Player, _ gate: ScrollGate, mostMs: Double) -> Bool {
    let isOver = DispatchSemaphore(value: 0)
    let thread = Thread { [self] in
      let times = Self.times(through: scrolling, gate).sorted()
      sortedMs.withLock { $0 = times }
      isOver.signal()
    }
    thread.qualityOfService = .userInteractive
    thread.start()
    guard isOver.wait(timeout: .now() + mostMs / 1000) == .success else {
      print("\(name): the events are not through after \(Int(mostMs)) ms")
      return false
    }
    print("\(name): \(description)")
    return true
  }

  var areShort: Bool {
    share(0.5) <= Self.mostMedianMs && share(0.999) <= Self.most999Ms
      && share(1) <= Self.mostWorstMs
  }

  private static func times(through scrolling: MadeUpTap.Player, _ gate: ScrollGate) -> [Double] {
    let clock = SystemClock()
    let kinds = [
      CGEvent.wheel(up: 1, aside: 1), .trackpadScroll(up: 5),
      .trackpadScroll(up: 5, isMomentum: true),
    ]
    // Every kind of block, and none, takes its turn.
    let blocks: [ScrollBlock] = [.nothing, .momentum, .everything]
    return (0..<events).map { index in
      gate.hold(blocks[index / 3 % 3], untilMs: clock.nowMs + 1000)
      let begin = clock.nowMs
      scrolling.send(kinds[index % 3])
      defer { usleep(100) }
      return clock.nowMs - begin
    }
  }

  /// This share of the events took no longer.
  private func share(_ part: Double) -> Double {
    sortedMs.withLock { $0[min(Int(Double($0.count) * part), $0.count - 1)] }
  }

  private var description: String {
    let us = { (ms: Double) in (ms * 1000).formatted(.number.precision(.fractionLength(1))) }
    return "\(Self.events) events, median \(us(share(0.5))) µs, "
      + "99.9% within \(us(share(0.999))) µs, worst \(us(share(1))) µs"
  }
}
