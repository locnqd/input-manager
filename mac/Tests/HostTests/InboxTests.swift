import InputCore
import Testing

@testable import Host

struct InboxTests {
  private func letter(_ event: ModuleEvent, atMs: Double = 0) -> Inbox.Letter {
    Inbox.Letter(event: event, sender: 0, run: 1, arrivedAtMs: atMs)
  }

  private func letter(
    fingers: Int32, device: UInt64 = 1, atMs: Double = 0
  ) -> Inbox.Letter {
    letter(
      .touch(TouchReport(atMs: atMs, device: device, fingers: fingers, points: [])), atMs: atMs)
  }

  @Test func theSameFingersWaitButNotForLong() {
    let inbox = Inbox()
    #expect(inbox.put(letter(fingers: 2)))
    #expect(inbox.takeAll().count == 1)
    for _ in 1..<Inbox.mostWaiting { #expect(!inbox.put(letter(fingers: 2))) }
    #expect(inbox.put(letter(fingers: 2)))
    #expect(inbox.takeAll().count == Inbox.mostWaiting)
  }

  @Test(arguments: [(1, 1), (3, 1), (0, 1), (2, 2)])
  func anyOtherReportCallsTheHost(fingers: Int32, device: UInt64) {
    let inbox = Inbox()
    _ = inbox.put(letter(fingers: 2))
    _ = inbox.takeAll()
    #expect(inbox.put(letter(fingers: fingers, device: device)))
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
    #expect(each.bench.dueAtMs.count == 7)
    // The same reports and wake-ups, in the same order.
    #expect(waiting.bench.questions == each.bench.questions)
  }

  /// The first touch was there before the module, so no core hears of it.
  @Test(arguments: [100.0, 1000])
  func theSilenceCountsFromTheLatestReport(landsAtMs: Double) async {
    let bench = await Bench.running()
    for step in 0...5 {
      let atMs = landsAtMs + Double(step) * 8
      bench.clock.advance(toMs: atMs)
      bench.player.touch(bench.report(fingers: 1, atMs: atMs))
      bench.host.queue.sync {}
    }
    bench.clock.advance(toMs: landsAtMs + 1040)
    #expect(bench.player.timesStarted == 1)
    bench.clock.advance(toMs: landsAtMs + 1042)
    #expect(bench.player.timesStarted == 2)
  }
}
