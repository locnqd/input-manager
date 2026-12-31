import DeveloperKit
import Host
import InputCore
import Synchronization
import Testing

@testable import TrackpadModule

private let threeFingers = [
  Point(x: 0.25, y: 0.5), Point(x: 0.5, y: 0.625), Point(x: 0.75, y: 0.5),
]

/// The module with made-up records, and all that it sends.
private final class Bench {
  let player = MadeUpTrackpad.Player()
  let clock = ManualClock(startingAtMs: 500_000)
  let module: TrackpadModule
  private let sent = Sent()

  private final class Sent: Sendable {
    let reports = Mutex<[TouchReport]>([])
  }

  init() throws {
    module = TrackpadModule(source: MadeUpTrackpad(player: player), clock: clock)
    let sent = sent
    try module.start { event in
      if case .touch(let report) = event { sent.reports.withLock { $0.append(report) } }
    }
  }

  /// `ownMs` is the time by the clock of the trackpad.
  func touch(_ points: [Point], ownMs: Double = 1000, recordLength: Int = 96) -> TouchReport? {
    player.touch(
      TouchReport(atMs: ownMs, device: 7, fingers: Int32(points.count), points: points),
      recordLength: recordLength)
    return sent.reports.withLock { $0.last }
  }
}

struct TrackpadModuleTests {
  @Test(arguments: [72, 80, 88, 96, 104, 112, 120, 128])
  func theLengthOfARecordIsMeasured(length: Int) throws {
    let report = try #require(try Bench().touch(threeFingers, recordLength: length))
    #expect(report.fingers == 3)
    #expect(report.points.map(\.x) == threeFingers.map(\.x))
    #expect(report.points.map(\.y) == threeFingers.map(\.y))
  }

  @Test func aRecordOfUnknownLengthIsNotGuessed() throws {
    let report = try #require(try Bench().touch(threeFingers, recordLength: 160))
    #expect(report.points.first?.x == 0.25)
    // Not a number, so that the core reports it.
    #expect(report.points.dropFirst().allSatisfy { $0.x.isNaN && $0.y.isNaN })
  }

  @Test func oneFingerNeedsNoLength() throws {
    let report = try #require(try Bench().touch([Point(x: 0.1, y: 0.9)], recordLength: 160))
    #expect(report.points.first?.x == 0.1)
  }

  @Test func theEndOfATouchHasNoPoints() throws {
    let bench = try Bench()
    _ = bench.touch(threeFingers)
    let report = try #require(bench.touch([]))
    #expect(report.fingers == 0 && report.points.isEmpty)
  }

  /// Its clock may be minutes behind that of the Mac.
  @Test func timesAreThoseOfTheHost() throws {
    let bench = try Bench()
    #expect(bench.touch(threeFingers, ownMs: 173_000)?.atMs == 500_000)
    // 5 ms late on its way, but made 8 ms after the first.
    bench.clock.advance(toMs: 500_013)
    #expect(bench.touch(threeFingers, ownMs: 173_008)?.atMs == 500_008)
  }

  @Test func afterStoppingNothingIsOpen() throws {
    let bench = try Bench()
    #expect(bench.player.isOpen)
    bench.module.stop()
    #expect(!bench.player.isOpen)
    #expect(bench.touch(threeFingers) == nil)
  }
}

struct TrackpadClockTests {
  @Test func aClockThatLosesTimeIsLinedUpAtTheNextTouch() {
    var clock = TrackpadClock()
    #expect(clock.hostTime(ofSeconds: 1, arrivingAtMs: 9000, startsTouch: true) == 9000)
    // 60 seconds later it is 120 ms behind.
    #expect(clock.hostTime(ofSeconds: 60.88, arrivingAtMs: 69_000, startsTouch: true) == 69_000)
    #expect(clock.hostTime(ofSeconds: 60.96, arrivingAtMs: 69_083, startsTouch: false) == 69_080)
  }

  /// Or a tap would seem too short to be one.
  @Test func aLateFirstReportDoesNotShortenTheTouch() {
    var clock = TrackpadClock()
    #expect(clock.hostTime(ofSeconds: 1, arrivingAtMs: 9060, startsTouch: true) == 9060)
    #expect(clock.hostTime(ofSeconds: 1.008, arrivingAtMs: 9061, startsTouch: false) == 9068)
    #expect(clock.hostTime(ofSeconds: 1.064, arrivingAtMs: 9064, startsTouch: false) == 9124)
    // The next touch is lined up by itself.
    #expect(clock.hostTime(ofSeconds: 1.2, arrivingAtMs: 9200, startsTouch: true) == 9200)
  }

  @Test func aClockThatJumpsIsLinedUpAnew() {
    var clock = TrackpadClock()
    _ = clock.hostTime(ofSeconds: 1, arrivingAtMs: 9000, startsTouch: true)
    #expect(clock.hostTime(ofSeconds: 5, arrivingAtMs: 9008, startsTouch: false) == 9008)
  }

  @Test func aTimeThatIsNoNumberIsReplaced() {
    var clock = TrackpadClock()
    #expect(clock.hostTime(ofSeconds: .nan, arrivingAtMs: 9000, startsTouch: true) == 9000)
  }
}
