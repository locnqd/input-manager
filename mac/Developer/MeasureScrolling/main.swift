import CoreGraphics
import DeveloperKit
import Foundation
import Host
import InputCore
import ScrollGate
import Synchronization

import class Host.Host  // Foundation has a Host too.

// Measures how long a scroll event is in the gate: with an app that has nothing
// to do, and while all that could hold it up hangs. The events are made up and
// go to nobody. `docs/dev/how-to/measure-scrolling.md` says more.

let clock = SystemClock()
let scrolling = MadeUpTap.Player()
let gate = ScrollGate(makeTap: { MadeUpTap(player: scrolling) })
let host = Host(
  makeCore: { try GestureCore(settings: GestureCore.defaultSettings) },
  runAction: { _, _, _ in }, scrollGate: gate)
await host.register(PlayedTouches(player: PlayedTouches.Player(), needs: .heldBack))
await host.setEnabled(true)
host.settle()
guard scrolling.isOpen else { fatalError("the gate is closed") }
gate.turnWheel(true)

/// Far more than a run takes. An event that waits for one of the hanging parts
/// waits as long.
let mostRunMs = 30_000.0

let calm = Delays("nothing else to do")
guard calm.measure(through: scrolling, gate, mostMs: mostRunMs) else { fail("scrolling waited") }

let stuck = StuckModule(mostMs: 2 * mostRunMs)
await stuck.hang(host)
let searches = SteadySearches()
searches.start()
while searches.count == 0 { try await Task.sleep(for: .milliseconds(1)) }
let countBefore = searches.count
let begin = clock.nowMs
let busy = Delays("actions wait, Host and main thread hang")
guard busy.measure(through: scrolling, gate, mostMs: mostRunMs) else {
  fail("scrolling waited for something that hung")
}
let tookMs = clock.nowMs - begin
let count = searches.count - countBefore
let hostHungToTheEnd = stuck.letGo()
searches.stop()
print(
  "  \(count) searches waited one after the other in \(Int(tookMs)) ms; "
    + "the Host hung to the end: \(hostHungToTheEnd)")

// A search takes about 200 ms. With pauses between them there were far fewer.
guard Double(count) >= tookMs / 400, count > 0, hostHungToTheEnd else {
  fail("nothing was waiting")
}
guard calm.areShort, busy.areShort else { fail("scrolling waited") }
print("RESULT: passed")

func fail(_ problem: String) -> Never {
  print("RESULT: failed, \(problem)")
  exit(2)
}
