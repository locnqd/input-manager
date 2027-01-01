import DeveloperKit
import Foundation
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
      TouchReport(atMs: ownMs, device: 1, fingers: Int32(points.count), points: points),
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

struct ContactReaderTests {
  /// Two records of 160 bytes. Where a record of the usual length would hold a
  /// position, there is something else that looks like one.
  private func points(seconds: Double) -> [Point] {
    withUnsafeTemporaryAllocation(byteCount: 320, alignment: 8) { room in
      room.initializeMemory(as: UInt8.self, repeating: 0)
      for record in [0, 160] {
        room.storeBytes(of: 7, toByteOffset: record, as: Int32.self)
        room.storeBytes(of: seconds, toByteOffset: record + 8, as: Double.self)
      }
      let position = ContactReader.usualLength + ContactReader.positionAt
      room.storeBytes(of: 0.5, toByteOffset: position, as: Float.self)
      room.storeBytes(of: 0.5, toByteOffset: position + 4, as: Float.self)
      var reader = ContactReader()
      return reader.points(
        in: RawTouch(
          device: 1, contacts: UnsafeRawPointer(room.baseAddress), count: 2, seconds: seconds))
    }
  }

  @Test func aRecordWithATimeIsMeasuredAndNeverGuessed() {
    #expect(points(seconds: 3)[1].x.isNaN)
  }

  @Test func onlyARecordWithoutATimeIsTakenToBeOfTheUsualLength() {
    #expect(points(seconds: 0)[1].x == 0.5)
  }
}

/// The framework is told to start and stop, but has nothing to say about
/// touches that are still on their way.
@Suite(.serialized) struct DeviceListTests {
  /// Lives as long as a list that has it. The Mac finds it again by its number.
  private final class MadeUpDevice: Sendable {
    let id: UInt32
    init(_ id: UInt32) { self.id = id }
  }
  private struct Devices {
    var there: [UInt32] = [1]
    weak var newest: MadeUpDevice?
    var startResult: Int32 = 0
    var calls: [String] = []
  }
  private static let devices = Mutex(Devices())

  private func source(startResult: Int32 = 0, tellsWhich: Bool = true) -> MultitouchSource {
    Self.devices.withLock { $0 = Devices(startResult: startResult) }
    return MultitouchSource {
      MultitouchFramework(
        createList: {
          let devices = DeviceListTests.devices.withLock { state in
            let devices = state.there.map { MadeUpDevice($0) }
            state.newest = devices.last
            return devices
          }
          return Unmanaged.passRetained(devices as CFArray)
        },
        register: { _, _ in DeviceListTests.devices.withLock { $0.calls.append("register") } },
        unregister: { _, _ in DeviceListTests.devices.withLock { $0.calls.append("unregister") } },
        start: { device, _ in
          let id = Unmanaged<MadeUpDevice>.fromOpaque(device).takeUnretainedValue().id
          let isRefused = DeviceListTests.refused.withLock { $0 == id }
          return isRefused ? 1 : DeviceListTests.devices.withLock { $0.startResult }
        },
        stop: { _ in DeviceListTests.devices.withLock { $0.calls.append("stop") } },
        identity: {
          tellsWhich ? UInt64(Unmanaged<MadeUpDevice>.fromOpaque($0).takeUnretainedValue().id) : 0
        })
    }
  }

  private var deviceIsThere: Bool { Self.devices.withLock { $0.newest != nil } }

  @Test func aDeviceThatWasStartedIsKeptForGood() throws {
    do {
      let source = source()
      try autoreleasepool { try source.start { _ in } }
      source.stop()
    }
    #expect(deviceIsThere)
    #expect(Self.devices.withLock { $0.calls } == ["register", "unregister", "stop"])
  }

  /// A Mac without a trackpad is asked every 5 seconds.
  @Test func aDeviceThatNeverStartedIsNot() {
    let source = source(startResult: 1)
    _ = autoreleasepool {
      #expect(throws: ModuleProblem("No trackpad found")) { try source.start { _ in } }
    }
    #expect(!deviceIsThere)
  }

  @Test(arguments: [true, false])
  func itKnowsWhetherThereAreOtherDevices(tellsWhich: Bool) throws {
    let source = source(tellsWhich: tellsWhich)
    #expect(!source.hasOtherDevices(), "none are opened")
    try source.start { _ in }
    for (there, isOther) in [
      ([1], false), ([1, 2], true), ([], true), ([2], tellsWhich), ([1], false),
    ] as [([UInt32], Bool)] {
      Self.devices.withLock { $0.there = there }
      autoreleasepool { #expect(source.hasOtherDevices() == isOther, "\(there)") }
      if there != [1] { #expect(!deviceIsThere, "this list goes again") }
    }
    Self.devices.withLock { $0.there = [2, 1] }
    source.stop()
    try source.start { _ in }
    Self.devices.withLock { $0.there = [1, 2] }
    #expect(!source.hasOtherDevices(), "the order says nothing")
    source.stop()
  }

  /// Or the trackpads would be opened anew without an end.
  @Test func aDeviceThatRefusesToStartIsTriedOnlyOnceMore() throws {
    let source = source()
    Self.devices.withLock { $0.there = [1, 2] }
    Self.refused.withLock { $0 = 2 }
    defer { Self.refused.withLock { $0 = nil } }
    try source.start { _ in }
    #expect(source.hasOtherDevices())
    source.stop()
    try source.start { _ in }
    #expect(!source.hasOtherDevices())
    source.stop()
  }
  private static let refused = Mutex<UInt32?>(nil)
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
