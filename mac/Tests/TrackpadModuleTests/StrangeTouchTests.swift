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
  let devices = Devices()
  private let seen = Seen()
  private final class Seen: Sendable {
    let actions = Mutex<[String]>([])
    let status = Mutex<HostStatus?>(nil)
  }

  final class Devices: DeviceWatching, Sendable {
    private struct Listener: Sendable { let changed: @Sendable () -> Void }
    private let listener = Mutex<Listener?>(nil)
    func start(_ changed: @escaping @Sendable () -> Void) {
      listener.withLock { $0 = Listener(changed: changed) }
    }
    func stop() { listener.withLock { $0 = nil } }
    func change() { listener.withLock { $0 }?.changed() }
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
      source: MadeUpTrackpad(player: player), clock: clock, deviceWatch: devices)
    await host.register(module)
  }

  var problem: String? { seen.status.withLock { $0?.modules.first?.problem?.message } }
  var actions: [String] { seen.actions.withLock { $0 } }

  func touch(_ fingers: Int, atMs: Double, ownMs: Double? = nil, recordLength: Int = 96) {
    clock.advance(toMs: atMs)
    player.touch(
      TouchReport(
        atMs: ownMs ?? atMs, device: 7, fingers: Int32(fingers),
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
    bench.devices.change()
    bench.host.settle()
    #expect(bench.player.isOpen)
    bench.touch(4, atMs: 21_030)
    bench.touch(0, atMs: 21_060)
    bench.clock.advance(toMs: 22_000)
    bench.host.settle()
    #expect(bench.actions == [])
    bench.tap(atMs: 23_000)
    #expect(bench.actions.count == 1)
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
