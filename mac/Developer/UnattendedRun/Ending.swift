import Synchronization

/// What has to be put right again, whether the run ends by itself or is cut
/// short. The last thing begun is the first to end, and nothing ends twice.
final class Ending: Sendable {
  private struct Step: Sendable {
    let run: @Sendable () -> Void
  }
  private let steps = Mutex<[Step]>([])

  func add(_ step: @escaping @Sendable () -> Void) {
    steps.withLock { $0.append(Step(run: step)) }
  }

  func run() {
    while let step = steps.withLock({ $0.popLast() }) { step.run() }
  }
}
