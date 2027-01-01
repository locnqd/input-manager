import Actions
import Foundation
import InputCore
import Synchronization

/// Keeps the action queue busy: one search after the other, each of which waits
/// for a copy that never comes. More are asked for than can run, so there is no
/// moment without one. Nothing reaches the Mac.
public final class SteadySearches: Sendable {
  /// One search takes at least 180 ms.
  private static let everyMs = 100.0

  private let ended: Counter
  private let actions: ActionQueue
  private let isOver = Atomic<Bool>(false)

  private final class Counter: Sendable {
    let count = Atomic<Int>(0)
  }

  /// How many searches are over so far.
  public var count: Int { ended.count.load(ordering: .relaxed) }

  public init() {
    let ended = Counter()
    self.ended = ended
    actions = ActionQueue(
      desktop: IdleDesktop(),
      searchEnded: { _ in ended.count.add(1, ordering: .relaxed) })
  }

  public func start() {
    let desktop = IdleDesktop()
    Thread.detachNewThread { [self] in
      while !isOver.load(ordering: .relaxed) {
        actions.run(.searchGoogle, for: .tap(fingers: 3, count: 1), dueAtMs: desktop.nowMs)
        desktop.sleep(ms: Self.everyMs)
      }
    }
  }

  public func stop() {
    isOver.store(true, ordering: .relaxed)
    actions.finish()
  }
}
