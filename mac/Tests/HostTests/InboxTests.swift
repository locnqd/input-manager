import InputCore
import Testing

@testable import Host

struct InboxTests {
  private func letter(_ event: ModuleEvent, run: Int = 1, atMs: Double = 0) -> Inbox.Letter {
    Inbox.Letter(content: .event(event, sender: 0, run: run), arrivedAtMs: atMs)
  }

  private func letter(
    fingers: Int32, device: UInt64 = 1, run: Int = 1, atMs: Double = 0
  ) -> Inbox.Letter {
    letter(
      .touch(TouchReport(atMs: atMs, device: device, fingers: fingers, points: [])), run: run,
      atMs: atMs)
  }

  @Test(arguments: [(1, 25), (2, 10), (3, 10), (4, 10)])
  func theSameFingersWaitForALimitedTime(fingers: Int32, most: Int) {
    let inbox = Inbox()
    #expect(inbox.put(letter(fingers: fingers)))
    #expect(inbox.takeAll().count == 1)
    for _ in 1..<most { #expect(!inbox.put(letter(fingers: fingers))) }
    #expect(inbox.put(letter(fingers: fingers)))
    #expect(inbox.takeAll().count == most)
  }

  /// Nothing that matters waits with a finger that moves the pointer.
  @Test(arguments: 0..<6)
  func whatComesWhileThePointerMovesCallsTheHost(what: Int) {
    let inbox = Inbox()
    _ = inbox.put(letter(fingers: 1))
    _ = inbox.takeAll()
    #expect(!inbox.put(letter(fingers: 1)))
    let settings = HostSettings(
      isEnabled: true, makeCore: { try GestureCore(settings: Bench.settings) })
    let arrives: [Inbox.Letter] = [
      letter(fingers: 0), letter(fingers: 2), letter(fingers: 1, device: 2),
      letter(.devicesChanged), Inbox.Letter(content: .settings(settings), arrivedAtMs: 0),
      Inbox.Letter(content: .openAllAnew, arrivedAtMs: 0),
    ]
    #expect(inbox.put(arrives[what]))
    #expect(inbox.takeAll().count == 2)
  }

  @Test(arguments: [(1, 1), (3, 1), (0, 1), (2, 2)])
  func anyOtherReportCallsTheHost(fingers: Int32, device: UInt64) {
    let inbox = Inbox()
    _ = inbox.put(letter(fingers: 2))
    _ = inbox.takeAll()
    #expect(inbox.put(letter(fingers: fingers, device: device)))
  }

  /// After sleep or silence, as many fingers as before are a new touch.
  @Test func theFirstReportOfANewStartCallsTheHost() {
    let inbox = Inbox()
    _ = inbox.put(letter(fingers: 4))
    _ = inbox.takeAll()
    #expect(inbox.put(letter(fingers: 4, run: 2)))
  }

  @Test func whatIsNoTouchNeverWaits() {
    let inbox = Inbox()
    for _ in 0..<2 {
      #expect(inbox.put(letter(.devicesChanged)))
      _ = inbox.takeAll()
    }
  }

  @Test func theHostIsCalledOnceAndGetsAllInOrder() {
    let inbox = Inbox()
    let calls = (0..<50).map { inbox.put(letter(fingers: Int32($0 % 5), atMs: Double($0))) }
    #expect(calls.filter { $0 }.count == 1)
    #expect(inbox.takeAll().map(\.arrivedAtMs) == (0..<50).map(Double.init))
    #expect(inbox.takeAll().isEmpty)
  }
}

/// Reports that wait for each other must change nothing that the user sees.
struct WaitingReportsTests {
  private static func reports(_ bench: Bench) -> [TouchReport] {
    var reports: [TouchReport] = []
    /// One report every 8 ms, from landing to lifting.
    func touch(_ fingers: Int, atMs: Double, forMs: Double, up: Float = 0) {
      let steps = Int(forMs / 8)
      for step in 0...steps {
        reports.append(
          bench.report(
            fingers: fingers, atMs: atMs + Double(step) * 8,
            up: up * Float(step) / Float(steps)))
      }
      reports.append(bench.report(fingers: 1, atMs: atMs + forMs + 8, up: up))
      reports.append(bench.report(fingers: 0, atMs: atMs + forMs + 16))
    }
    touch(4, atMs: 1000, forMs: 120, up: 0.3)
    touch(4, atMs: 2000, forMs: 64)
    touch(4, atMs: 3000, forMs: 64)
    touch(4, atMs: 3200, forMs: 64)
    touch(3, atMs: 4000, forMs: 96)
    touch(4, atMs: 5000, forMs: 1600, up: 0.3)
    touch(1, atMs: 7000, forMs: 2400, up: 0.5)
    // The tap before is due while two fingers move.
    touch(4, atMs: 10_000, forMs: 64)
    touch(2, atMs: 10_200, forMs: 800, up: 0.3)
    touch(4, atMs: 12_000, forMs: 200, up: 0.25)
    // And while one finger moves the pointer.
    touch(4, atMs: 13_000, forMs: 64)
    touch(1, atMs: 13_200, forMs: 800, up: 0.3)
    return reports
  }

  /// The actions so far and what scrolling is held back, after each report.
  private func play(takingEach: Bool) async -> (trace: [String], bench: Bench) {
    let bench = await Bench.running()
    var trace: [String] = []
    for report in Self.reports(bench) {
      bench.clock.advance(toMs: report.atMs)
      bench.player.touch(report)
      // Otherwise only if the Host was called.
      if takingEach { bench.host.settle() } else { bench.host.queue.sync {} }
      trace.append("\(report.atMs) \(bench.actions) \(await bench.host.scrollBlock)")
    }
    bench.clock.advance(toMs: 15_000)
    return (trace + bench.actions, bench)
  }

  @Test func everyActionRunsAtTheSameTime() async {
    let (each, waiting) = (await play(takingEach: true), await play(takingEach: false))
    #expect(waiting.trace == each.trace)
    #expect(waiting.bench.dueAtMs == each.bench.dueAtMs)
    #expect(each.bench.dueAtMs.count == 8)
    // The same reports and wake-ups, in the same order.
    #expect(waiting.bench.questions == each.bench.questions)
  }

  /// Two trackpads at once, touches that end without a word, sleep, new settings
  /// and reports that cannot be true. Each list of events is played twice.
  @Test func nothingThatComesInBetweenMakesADifference() async {
    var actions = 0
    for seed in 0..<400 {
      let (each, waiting) = (
        await playAtRandom(seed: seed, takingEach: true),
        await playAtRandom(seed: seed, takingEach: false)
      )
      #expect(waiting.trace == each.trace, "seed \(seed)")
      #expect(waiting.bench.dueAtMs == each.bench.dueAtMs, "seed \(seed)")
      #expect(waiting.bench.timesDropped == each.bench.timesDropped, "seed \(seed)")
      #expect(waiting.bench.player.timesStarted == each.bench.player.timesStarted, "seed \(seed)")
      actions += each.bench.actions.count
    }
    #expect(actions > 400)
  }

  /// The actions so far after each report, and what scrolling is held back. Only
  /// after a report that cannot be true may scrolling be free a little later.
  private func playAtRandom(
    seed: Int, takingEach: Bool
  ) async -> (trace: [String], bench: Bench) {
    var random = Seeded(state: UInt64(seed))
    func oneIn(_ count: Int) -> Bool { Int.random(in: 0..<count, using: &random) == 0 }
    let hasStrange = seed % 4 == 0
    let bench = await Bench.running()
    let sameSettings = HostSettings(
      isEnabled: true, makeCore: { try GestureCore(settings: Bench.settings) })
    var (trace, atMs) = ([String](), 2000.0)
    var fingers: [UInt64: (count: Int, up: Float)] = [1: (0, 0), 2: (0, 0)]

    func pass(ms: Double) {
      atMs += ms
      bench.clock.advance(toMs: atMs)
    }
    func look() async {
      if takingEach { bench.host.settle() } else { bench.host.queue.sync {} }
      let block = hasStrange ? "" : "\(await bench.host.scrollBlock)"
      trace.append("\(atMs) \(bench.actions) \(block)")
    }
    /// Every trackpad with a finger on it reports.
    func report(strange: Bool = false) async {
      for (device, touch) in fingers.sorted(by: { $0.key < $1.key }) where touch.count > 0 {
        let up = strange ? Float.nan : touch.up
        bench.player.touch(bench.report(fingers: touch.count, atMs: atMs, device: device, up: up))
      }
      await look()
    }
    for _ in 0..<12 {
      let device: UInt64 = oneIn(4) ? 2 : 1
      let count = [1, 2, 3, 4, 4, 4].randomElement(using: &random)!
      let speed: Float = [0, 0, 0.02, -0.02].randomElement(using: &random)!
      fingers[device] = (count, 0)
      for _ in 0..<Int.random(in: 1...40, using: &random) {
        pass(ms: 8)
        fingers[device]!.up = min(max(fingers[device]!.up + speed, -0.35), 0.55)
        await report(strange: hasStrange && oneIn(60))
        if oneIn(200) {
          bench.host.fallAsleep()
          pass(ms: 300)
          bench.host.restartModules()
          bench.host.queue.sync {}
        }
        if oneIn(200) {
          bench.host.change(to: sameSettings)
        }
      }
      // Now and then the end is lost.
      if oneIn(8) { fingers[device] = (0, 0) }
      for left in [count - 1, 0] where fingers[device]!.count > left {
        pass(ms: 8)
        fingers[device]!.count = left
        if left == 0 { bench.player.touch(bench.report(fingers: 0, atMs: atMs, device: device)) }
        await report()
      }
      pass(ms: [20, 100, 360, 1100, 2600].randomElement(using: &random)!)
      await look()
    }
    pass(ms: 5000)
    await look()
    return (trace, bench)
  }

  /// Also if the Host was so busy that it takes up both at once.
  @Test func aTouchRightAfterNewSettingsGoesByThem() async {
    let bench = await Bench.running()
    var settings = Bench.settings
    settings.four_finger_taps.once = .refreshPage
    bench.clock.advance(toMs: 1000)
    bench.host.queue.suspend()
    bench.host.change(
      to: HostSettings(
        isEnabled: true, makeCore: { [settings] in try GestureCore(settings: settings) }))
    for (fingers, atMs) in [(4, 1000.0), (4, 1032), (3, 1064), (0, 1072)] {
      bench.player.touch(bench.report(fingers: fingers, atMs: atMs))
    }
    bench.host.queue.resume()
    bench.host.settle()
    bench.clock.advance(toMs: 2000)
    #expect(bench.actions == ["tap 4F x1 -> refresh_page"])
  }

  /// The first touch was there before the module, so no core hears of it.
  @Test(arguments: [100.0, 1000])
  func theSilenceCountsFromTheLatestReport(landsAtMs: Double) async {
    let bench = await Bench.running()
    for step in 0...20 {
      let atMs = landsAtMs + Double(step) * 8
      bench.clock.advance(toMs: atMs)
      bench.player.touch(bench.report(fingers: 1, atMs: atMs))
      bench.host.queue.sync {}
    }
    bench.clock.advance(toMs: landsAtMs + 1160)
    #expect(bench.player.timesStarted == 1)
    bench.clock.advance(toMs: landsAtMs + 1162)
    #expect(bench.player.timesStarted == 2)
  }

  /// No later report comes, so only the check for silence can open the trackpad
  /// anew.
  @Test(arguments: [true, false])
  func theLastReportAroundAFaultIsNotForgotten(comesDuringTheFault: Bool) async {
    let failure = Failure()
    let bench = await Bench.running(failure: failure)
    let last = bench.report(fingers: 4, atMs: 1008)
    bench.clock.advance(toMs: 1000)
    if comesDuringTheFault {
      let player = bench.player
      failure.meanwhile.withLock { $0 = { player.touch(last) } }
    }
    failure.isDue = true
    bench.player.touch(bench.report(fingers: 4, atMs: 1000))
    bench.host.queue.sync {}
    if !comesDuringTheFault { bench.player.touch(last) }
    // The Host may have called itself.
    for _ in 0..<2 { bench.host.queue.sync {} }
    bench.clock.advance(toMs: 2100)
    #expect(bench.player.timesStarted == 2)
  }

  enum Interruption: CaseIterable {
    case away, sleep, shutDown, restart, settings
  }

  @Test(arguments: Interruption.allCases)
  func whatWaitsIsTakenBeforeAnInterruption(_ interruption: Interruption) async {
    let bench = await Bench.running()
    bench.clock.advance(toMs: 1000)
    for atMs in [1000.0, 1008] {
      bench.player.touch(bench.report(fingers: 4, atMs: atMs))
      bench.host.queue.sync {}
    }
    #expect(bench.questions.count == 1, "the second one waits")
    switch interruption {
    case .away: bench.host.setAway(true)
    case .sleep: bench.host.fallAsleep()
    case .shutDown: bench.host.shutDown()
    case .restart: bench.host.restartModules()
    case .settings:
      bench.host.change(
        to: HostSettings(isEnabled: true, makeCore: { try GestureCore(settings: Bench.settings) }))
    }
    bench.host.queue.sync {}
    #expect(bench.questions.count == 2)
  }

  /// They are in the inbox, but the Host was not called yet.
  @Test func settingsThatWaitDoNotOpenTheAppAgainAtItsEnd() async {
    let bench = await Bench.running()
    let settings = HostSettings(
      isEnabled: true, makeCore: { try GestureCore(settings: Bench.settings) })
    _ = bench.host.inbox.put(Inbox.Letter(content: .settings(settings), arrivedAtMs: 0))
    bench.host.shutDown()
    bench.host.settle()
    #expect(!bench.player.isOpen)
  }
}

private struct Seeded: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
