import DeveloperKit
import Foundation
import InputCore
import Synchronization
import Testing

import class Host.Host
import struct Host.HostStatus
import struct Host.TouchReport

@testable import TrackpadModule

/// Made-up records through the real module, Host and core: what a broken or a
/// changed trackpad leads to.
private final class StrangeBench {
  let clock = ManualClock(startingAtMs: 10_000)
  let player = MadeUpTrackpad.Player()
  let host: Host
  private let seen = Seen()
  private final class Seen: Sendable {
    let actions = Mutex<[String]>([])
    let status = Mutex<HostStatus?>(nil)
  }

  private static var copyOnTap: Settings {
    var settings = GestureCore.defaultSettings
    settings.four_finger_taps = TapGroup(
      enabled: true, once: .copy, twice: .none, three_times: .none)
    return settings
  }

  init() async {
    let seen = seen
    host = Host(
      clock: clock, makeCore: { try GestureCore(settings: Self.copyOnTap) },
      runAction: { action, _, _ in seen.actions.withLock { $0.append(action.name ?? "?") } },
      statusChanged: { new in seen.status.withLock { $0 = new } })
    await register()
    await host.setEnabled(true)
    clock.advance(toMs: 20_000)
  }

  private func register() async {
    let module = TrackpadModule(
      source: MadeUpTrackpad(player: player), clock: clock,
      deviceWatch: MadeUpDeviceWatch(player: player))
    await host.register(module)
  }

  var problem: String? { seen.status.withLock { $0?.modules.first?.problem?.message } }
  var actions: [String] { seen.actions.withLock { $0 } }

  func touch(_ fingers: Int, atMs: Double, ownMs: Double? = nil, recordLength: Int = 96) {
    clock.advance(toMs: atMs)
    player.touch(
      TouchReport(
        atMs: ownMs ?? atMs, device: 1, fingers: Int32(fingers),
        points: (0..<fingers).map { Point(x: 0.3 + Float($0) * 0.1, y: 0.4) }),
      recordLength: recordLength)
    host.settle()
  }

  /// A tap with four fingers. `strangeMs` is added to the time of one report.
  func tap(atMs: Double, strangeMs: Double = 0, recordLength: Int = 96) {
    for step in 0..<8 {
      touch(
        4, atMs: atMs + Double(step) * 8,
        ownMs: atMs + Double(step) * 8 + (step == 4 ? strangeMs : 0), recordLength: recordLength)
    }
    touch(3, atMs: atMs + 64)
    touch(0, atMs: atMs + 72)
    clock.advance(toMs: atMs + 900)
    host.settle()
  }
}

struct StrangeTouchTests {
  @Test func oneOddTimeCostsOneTapOnly() async {
    let bench = await StrangeBench()
    bench.tap(atMs: 21_000, strangeMs: -300)
    #expect(bench.actions == [])
    #expect(bench.problem == nil)
    bench.tap(atMs: 22_000)
    #expect(bench.actions.count == 1)
    bench.host.shutDown()
  }

  @Test(arguments: [-16.0, -300, -5000, .nan])
  func timesThatKeepRunningBackwardsSwitchItOff(strangeMs: Double) async {
    let bench = await StrangeBench()
    for index in 0..<4 { bench.tap(atMs: 21_000 + Double(index) * 1000, strangeMs: strangeMs) }
    #expect(bench.actions == [])
    #expect(bench.problem == "Touch data is not usable")
    #expect(!bench.player.isOpen)
    bench.host.shutDown()
  }

  /// The watch comes before the list, or nobody would hear of it.
  @Test func aTrackpadThatComesWhileTheOthersAreOpenedIsHeard() throws {
    let player = MadeUpTrackpad.Player()
    let module = TrackpadModule(
      source: MadeUpTrackpad(player: player), clock: ManualClock(),
      deviceWatch: MadeUpDeviceWatch(player: player))
    player.duringTheNextStart { player.plug(2, isThere: true) }
    let notices = Mutex(0)
    try module.start { event in
      if case .devicesChanged = event { notices.withLock { $0 += 1 } }
    }
    #expect(notices.withLock { $0 } == 1)
    #expect(module.hasOtherDevices())
    module.stop()
  }

  /// Without a time, a hand that rests looks like a tap.
  @Test(arguments: [40.0, 120, 500, 980])
  func aClockThatStandsStillSwitchesItOff(restsMs: Double) async {
    let bench = await StrangeBench()
    for index in 0..<4 {
      let atMs = 21_000 + Double(index) * 2000
      for step in stride(from: 0, through: restsMs, by: 8) {
        bench.touch(4, atMs: atMs + step, ownMs: 21_000)
      }
      bench.touch(3, atMs: atMs + restsMs + 8, ownMs: 21_000)
      bench.touch(0, atMs: atMs + restsMs + 16, ownMs: 21_000)
      bench.clock.advance(toMs: atMs + restsMs + 800)
      bench.host.settle()
    }
    #expect(bench.actions == [])
    #expect(bench.problem == "Touch data is not usable")
    bench.host.shutDown()
  }

  /// A later macOS may make the records longer than can be measured.
  @Test func anUnknownRecordLengthSwitchesItOff() async {
    let bench = await StrangeBench()
    for index in 0..<4 { bench.tap(atMs: 21_000 + Double(index) * 1000, recordLength: 160) }
    #expect(bench.actions == [])
    #expect(bench.problem == "Touch data is not usable")
    bench.host.shutDown()
  }

  @Test func aFloodSwitchesItOff() async {
    let bench = await StrangeBench()
    for index in 0..<40_000 { bench.touch(4, atMs: 21_000 + Double(index) * 0.1) }
    #expect(bench.actions == [])
    #expect(bench.problem == "Touch data is not usable")
    bench.host.shutDown()
  }

  /// After a hold-up, the reports of a whole second come at once.
  @Test func manyLateReportsAreNoFlood() async {
    let bench = await StrangeBench()
    for index in 0..<125 { bench.touch(1, atMs: 22_000, ownMs: 21_000 + Double(index) * 8) }
    bench.touch(0, atMs: 22_000)
    for index in 0..<3 { bench.tap(atMs: 23_000 + Double(index) * 1000) }
    #expect(bench.actions.count == 3)
    #expect(bench.problem == nil)
    bench.host.shutDown()
  }

  @Test func aTrackpadThatFallsSilentIsOpenedAnewAndThenSwitchedOff() async {
    let bench = await StrangeBench()
    for index in 1...3 {
      let atMs = 20_000 + Double(index) * 3000
      bench.touch(4, atMs: atMs)
      bench.clock.advance(toMs: atMs + 1100)
      bench.host.settle()
      bench.host.settle()
      #expect(bench.player.isOpen == (index < 3))
      if index == 1 {
        // The next touch works.
        bench.tap(atMs: atMs + 1700)
        #expect(bench.actions.count == 1)
      }
    }
    #expect(bench.problem == "Touches end without a word from the trackpad")
    bench.host.shutDown()
  }

  @Test func aTrackpadThatComesOrGoesEndsTheTouchAndNothingElse() async {
    let bench = await StrangeBench()
    bench.touch(4, atMs: 21_000)
    bench.player.plug(isThere: true)
    bench.host.settle()
    bench.touch(4, atMs: 21_450)
    #expect(bench.player.timesStarted == 1)
    bench.clock.advance(toMs: 21_501)
    #expect(bench.player.timesStarted == 2)
    bench.touch(4, atMs: 21_530)
    bench.touch(0, atMs: 21_560)
    bench.clock.advance(toMs: 22_400)
    bench.host.settle()
    #expect(bench.actions == [])
    bench.tap(atMs: 23_000)
    #expect(bench.actions.count == 1)
    bench.host.shutDown()
  }

  /// Otherwise the notice would end a touch that is fine.
  @Test func aNoticeAboutTheSameTrackpadsChangesNothing() async {
    let bench = await StrangeBench()
    bench.player.notice()
    bench.host.settle()
    for ms in stride(from: 20_400.0, through: 23_600, by: 400) { bench.tap(atMs: ms + 8) }
    bench.clock.advance(toMs: 60_000)
    #expect(bench.player.timesStarted == 1)
    #expect(bench.actions.count == 9)
    bench.host.shutDown()
  }

  /// Asks the real macOS for the devices that there are. None is opened.
  @Test func theRealWatchStartsAndStops() async throws {
    let news = Atomic(0)
    let watch = DeviceWatch()
    for _ in 1...3 { watch.start { news.add(1, ordering: .relaxed) } }
    try await Task.sleep(for: .milliseconds(1300))
    #expect(news.load(ordering: .relaxed) == 0, "what was there before is no news")
    watch.stop()
    watch.stop()
  }

  /// No trackpad can be made up here, but a disk in memory can.
  @Test func theRealWatchTellsOfWhatComesAndGoes() async throws {
    let news = Atomic(0)
    let watch = DeviceWatch(devicesNamed: "IOMedia")
    watch.start { news.add(1, ordering: .relaxed) }
    let disk = try hdiutil("attach", "-nomount", "ram://2048")
    let hasNews = { (count: Int) in
      for _ in 1...100 where news.load(ordering: .relaxed) < count {
        try await Task.sleep(for: .milliseconds(50))
      }
      return news.load(ordering: .relaxed) >= count
    }
    #expect(try await hasNews(1))
    let before = news.load(ordering: .relaxed)
    _ = try hdiutil("detach", disk)
    #expect(try await hasNews(before + 1))
    watch.stop()
  }

  private func hdiutil(_ arguments: String...) throws -> String {
    let (process, output) = (Process(), Pipe())
    process.executableURL = URL(filePath: "/usr/bin/hdiutil")
    process.arguments = arguments
    process.standardOutput = output
    try process.run()
    let said = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    try #require(process.terminationStatus == 0)
    return said.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
