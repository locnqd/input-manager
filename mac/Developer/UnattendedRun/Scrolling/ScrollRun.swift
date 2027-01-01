import CoreGraphics
import DeveloperKit
import Foundation
import Host
import InputCore
import MouseModule
import ScrollGate

import class Host.Host  // Foundation has a Host too.

/// Host, core, gate and mouse module as in the app, with made-up touches. Shows
/// in real time what happens to scrolling. The tap is the real one or a made-up
/// one.
struct ScrollRun {
  /// The Host leaves out fingers that are down right after the start.
  private static let startsForMs = 600.0
  /// The gate is free again this long after the last report, whatever hangs.
  private static let freeAfterMs = 1000.0
  /// Half of what an action waits. Whoever waits for one is above it.
  static let mostDelayMs = 90.0

  let stream: ScrollStream
  private let hangsForMs: Double
  private let host: Host
  private let trackpad = PlayedTouches.Player()
  private let clock = SystemClock()

  /// The Host hangs for `hangsForMs` at most, which is far longer than needed.
  init(
    stream: ScrollStream, hangsForMs: Double = 10_000,
    makeTap: @escaping @Sendable () -> any ScrollTap
  ) {
    self.stream = stream
    self.hangsForMs = hangsForMs
    var settings = GestureCore.defaultSettings
    settings.four_finger_swipes = SwipeGroup(enabled: true, up: .newTab, down: .none)
    host = Host(
      makeCore: { [settings] in try GestureCore(settings: settings) },
      // The gestures count, not what they are set to do.
      runAction: { _, _, _ in },
      scrollGate: ScrollGate(makeTap: makeTap),
      log: { print("  \($0)") })
  }

  func end() { host.shutDown() }

  /// Returns what went wrong, or nil.
  func problem() async -> String? {
    if let problem = expect(.free, "before the app starts") { return problem }
    if let problem = measure("without the app") { return problem }

    await host.register(PlayedTouches(player: trackpad, needs: .heldBack))
    await host.register(MouseModule(direction: AlwaysNatural()))
    await host.setEnabled(true)
    sleep(ms: Self.startsForMs)
    if let problem = expect(.freeAndTurned, "with the app, no touch") { return problem }
    if let problem = lookDuringASwipe() { return problem }
    if let problem = await measureWhileAllWaits() { return problem }
    if let problem = await lookWhileTheHostHangsInASwipe() { return problem }
    end()
    return expect(.free, "after the app was switched off")
  }

  private func lookDuringASwipe() -> String? {
    for step in 0...10 { touch(4, up: Float(step) * 0.02) }
    if let problem = expect(.allHeld, "in the middle of a swipe") { return problem }
    touch(4, up: 0.2)
    touch(0)
    if let problem = expect(.momentumHeld, "after the swipe") { return problem }
    for _ in 0...5 { touch(2) }
    let problem = expect(.freeAndTurned, "with a new touch")
    touch(0)
    return problem
  }

  private func measureWhileAllWaits() async -> String? {
    let searches = SteadySearches()
    searches.start()
    defer { searches.stop() }
    let stuck = await hangHost()
    let countBefore = searches.count
    let problem = measure("while actions wait and the Host hangs")
    // Asked after the last event has arrived.
    let hungToTheEnd = stuck.letGo()
    if let problem { return problem }
    guard hungToTheEnd else { return "the Host did not hang to the end" }
    guard searches.count > countBefore else { return "no action was waiting" }
    host.settle()
    return nil
  }

  private func lookWhileTheHostHangsInASwipe() async -> String? {
    for step in 0...3 { touch(4, up: Float(step) * 0.02) }
    let lastMs = clock.nowMs
    let stuck = await hangHost()
    if let problem = expect(.allHeld, "the Host hangs in the middle of a swipe") {
      _ = stuck.letGo()
      return problem
    }
    sleep(ms: lastMs + Self.freeAfterMs + 100 - clock.nowMs)
    let problem = expect(.freeAndTurned, "a second later, and it still hangs")
    guard stuck.letGo() else { return "the Host did not hang so long" }
    host.settle()
    touch(0)
    return problem
  }

  /// Returns as soon as the Host hangs.
  private func hangHost() async -> StuckModule {
    let stuck = StuckModule(mostMs: hangsForMs)
    await stuck.hang(host)
    return stuck
  }

  /// A finger report, as if the trackpad had sent it now.
  private func touch(_ fingers: Int, up: Float = 0) {
    let points = (0..<fingers).map { Point(x: 0.3 + Float($0) * 0.1, y: 0.4 + up) }
    trackpad.touch(
      TouchReport(atMs: clock.nowMs, device: 1, fingers: Int32(fingers), points: points))
    host.settle()
    sleep(ms: 8)
  }

  private func expect(_ expected: ScrollLook, _ when: String) -> String? {
    let look = ScrollLook(through: stream)
    if let reason = stream.stoppedBecause { return reason }
    print("\(when): \(look)")
    return look == expected ? nil : "\(when), expected: \(expected)"
  }

  /// Sends 500 events, 4 ms apart, and prints how late they arrive.
  private func measure(_ when: String) -> String? {
    let numbers = (0..<500).map { index in
      defer { sleep(ms: 4) }
      return stream.send(index % 2 == 0 ? .trackpadScroll(up: 1) : .wheel(up: 1))
    }
    stream.wait(for: numbers, mostMs: 500)
    if let reason = stream.stoppedBecause { return reason }
    let delays = numbers.compactMap { stream.arrival(of: $0)?.delayMs }.sorted()
    guard delays.count == numbers.count, let worst = delays.last else {
      return "\(when), only \(delays.count) of \(numbers.count) events arrived"
    }
    let text = { (ms: Double) in ms.formatted(.number.precision(.fractionLength(2))) }
    print(
      "\(when): \(delays.count) events, median \(text(delays[delays.count / 2])) ms, "
        + "worst \(text(worst)) ms")
    return worst < Self.mostDelayMs ? nil : "\(when), scrolling waited"
  }

  private func sleep(ms: Double) {
    if ms > 0 { Thread.sleep(forTimeInterval: ms / 1000) }
  }
}
