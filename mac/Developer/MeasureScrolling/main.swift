import Actions
import CoreGraphics
import DeveloperKit
import Foundation
import Host
import InputCore
import ScrollGate
import Synchronization

import class Host.Host  // Foundation has a Host too.

// Measures how long a scroll event is in the gate: with an app that has nothing
// to do, and while an action waits and the Host hangs. The events are made up
// and go to nobody. `docs/dev/how-to/measure-scrolling.md` says more.

let eventsPerRun = 10_000
/// Fails above these. They are far below the 180 ms that an action waits, and
/// far above what a busy machine adds by itself.
let mostMedianMs = 0.1
let mostWorstMs = 90.0

let clock = SystemClock()
let scrolling = MadeUpTap.Player()
let gate = ScrollGate(makeTap: { MadeUpTap(player: scrolling) })
let actions = ActionQueue(desktop: IdleDesktop())
let host = Host(
  makeCore: { try GestureCore(settings: GestureCore.defaultSettings) },
  runAction: { _, _ in }, scrollGate: gate)
await host.register(PlayedTouches(player: PlayedTouches.Player(), needs: .heldBack))
await host.setEnabled(true)
host.settle()
guard scrolling.isOpen else { fatalError("the gate is closed") }
gate.turnWheel(true)

/// Sends the events on a thread like that of the real tap, about ten in each
/// millisecond, and returns how long each was in the gate.
func measure() async -> [Double] {
  await withCheckedContinuation { done in
    let thread = Thread {
      let kinds = [
        CGEvent.wheel(up: 1, aside: 1), .trackpadScroll(up: 5),
        .trackpadScroll(up: 5, isMomentum: true),
      ]
      var times: [Double] = []
      times.reserveCapacity(eventsPerRun)
      for index in 0..<eventsPerRun {
        // Every kind of block, and none, takes its turn.
        let blocks: [ScrollBlock] = [.nothing, .momentum, .everything]
        gate.hold(blocks[index / 3 % 3], untilMs: clock.nowMs + 1000)
        let begin = clock.nowMs
        scrolling.send(kinds[index % 3])
        times.append(clock.nowMs - begin)
        usleep(100)
      }
      done.resume(returning: times)
    }
    thread.qualityOfService = .userInteractive
    thread.start()
  }
}

func report(_ name: String, _ times: [Double]) -> Bool {
  let sorted = times.sorted()
  let us = { (ms: Double) in (ms * 1000).formatted(.number.precision(.fractionLength(1))) }
  let median = sorted[sorted.count / 2]
  let worst = sorted.last!
  print(
    "\(name): \(times.count) events, median \(us(median)) µs, "
      + "99.9% within \(us(sorted[sorted.count * 999 / 1000])) µs, worst \(us(worst)) µs")
  return median <= mostMedianMs && worst <= mostWorstMs
}

let calm = report("nothing else to do", await measure())

// More searches than the run is long, each of which waits 180 ms for a copy.
let search = Gesture.tap(fingers: 3, count: 1)
let beforeOne = clock.nowMs
actions.run(.searchGoogle, for: search)
actions.finish()
let oneActionMs = clock.nowMs - beforeOne

let hostHangs = Atomic<Bool>(false)
let actionsWait = Atomic<Bool>(true)
for _ in 0..<60 { actions.run(.searchGoogle, for: search) }
Thread.detachNewThread {
  actions.finish()
  actionsWait.store(false, ordering: .relaxed)
}
Task {
  await host.register(
    StuckModule(forMs: 8000) { hostHangs.store(true, ordering: .relaxed) })
  hostHangs.store(false, ordering: .relaxed)
}
while !hostHangs.load(ordering: .relaxed) { try await Task.sleep(for: .milliseconds(1)) }

let busy = report("an action waits, the Host hangs", await measure())
let bothStillWait =
  hostHangs.load(ordering: .relaxed) && actionsWait.load(ordering: .relaxed)
print("  one action waited \(Int(oneActionMs)) ms; both still waited at the end: \(bothStillWait)")

let isProven = oneActionMs >= 180 && bothStillWait
let problem = isProven ? "scrolling waited" : "nothing was waiting"
let passed = calm && busy && isProven
print("RESULT: \(passed ? "passed" : "failed, \(problem)")")
exit(passed ? 0 : 2)
