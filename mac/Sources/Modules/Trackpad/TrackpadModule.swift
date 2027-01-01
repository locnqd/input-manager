import Host
import InputCore
import SettingsStorage
import Synchronization

/// Listens to all trackpads and passes on where the fingers are.
public final class TrackpadModule: Module {
  public let id = "trackpad"
  public let title = "Trackpad gestures"

  /// What is known about each trackpad. The reports may come from any thread.
  private struct Device {
    var clock = TrackpadClock()
    var reader = ContactReader()
    var check = ReportCheck()
    var wasTouched = false
  }

  private let source: any TouchSource
  private let clock: any HostClock
  private let deviceWatch: any DeviceWatching
  /// A swipe may keep the page from scrolling.
  private var scrolling = ScrollNeeds.heldBack
  /// Only there while the module is on.
  private var send: (@Sendable (ModuleEvent) -> Void)?

  public init(
    source: any TouchSource = MultitouchSource(), clock: any HostClock = SystemClock(),
    deviceWatch: any DeviceWatching = DeviceWatch()
  ) {
    self.deviceWatch = deviceWatch
    self.source = source
    self.clock = clock
  }

  public func take(_ settings: SettingsSection) {
    let holdsBack = TrackpadSettings(settings).forCore.mayHoldBackScrolling
    scrolling = holdsBack ? .heldBack : []
    send?(.scrolling(scrolling))
  }

  public func start(
    sending send: @escaping @Sendable (ModuleEvent) -> Void
  ) throws(ModuleProblem) {
    let devices = Devices()
    let clock = clock
    // First, or one that comes in between would be missed.
    deviceWatch.start { send(.devicesChanged) }
    try listen { raw in
      let touches = devices.all.withLock { all in
        Self.read(raw, by: &all[raw.device, default: Device()], nowMs: clock.nowMs)
      }
      for touch in touches { send(.touch(touch)) }
    }
    self.send = send
    send(.scrolling(scrolling))
  }

  private func listen(_ report: @escaping @Sendable (RawTouch) -> Void) throws(ModuleProblem) {
    do {
      try source.start(report)
    } catch {
      deviceWatch.stop()
      throw error
    }
  }

  public func hasOtherDevices() -> Bool { source.hasOtherDevices() }

  public func stop() {
    send = nil
    deviceWatch.stop()
    source.stop()
  }

  private static func read(_ raw: RawTouch, by device: inout Device, nowMs: Double) -> [TouchReport]
  {
    let verdict = device.check.weigh(raw, isTouched: device.wasTouched, nowMs: nowMs)
    if verdict == .tooMany { return [] }
    let startsTouch = raw.count > 0 && !device.wasTouched
    device.wasTouched = raw.count > 0
    let report = TouchReport(
      atMs: device.clock.hostTime(
        ofSeconds: raw.seconds, arrivingAtMs: nowMs, startsTouch: startsTouch),
      device: raw.device,
      fingers: raw.count,
      points: device.reader.points(in: raw))
    if verdict == .good { return [report] }
    // The core leaves out a touch with a place that is no number, and counts.
    let strange = TouchReport(
      atMs: report.atMs, device: raw.device, fingers: 1, points: [Point(x: .nan, y: .nan)])
    return raw.count > 0 ? [strange] : [strange, report]
  }

  private final class Devices: Sendable {
    let all = Mutex<[UInt64: Device]>([:])
  }
}
