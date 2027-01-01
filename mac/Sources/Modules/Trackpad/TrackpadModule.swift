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
    var wasTouched = false
  }

  private let source: any TouchSource
  private let clock: any HostClock
  /// A swipe may keep the page from scrolling.
  private var scrolling = ScrollNeeds.heldBack
  /// Only there while the module is on.
  private var send: (@Sendable (ModuleEvent) -> Void)?

  public init(
    source: any TouchSource = MultitouchSource(), clock: any HostClock = SystemClock()
  ) {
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
    try source.start { raw in
      let touch = devices.all.withLock { all in
        Self.read(raw, by: &all[raw.device, default: Device()], nowMs: clock.nowMs)
      }
      send(.touch(touch))
    }
    self.send = send
    send(.scrolling(scrolling))
  }

  public func stop() {
    send = nil
    source.stop()
  }

  private static func read(_ raw: RawTouch, by device: inout Device, nowMs: Double) -> TouchReport {
    let startsTouch = raw.count > 0 && !device.wasTouched
    device.wasTouched = raw.count > 0
    return TouchReport(
      atMs: device.clock.hostTime(
        ofSeconds: raw.seconds, arrivingAtMs: nowMs, startsTouch: startsTouch),
      device: raw.device,
      fingers: raw.count,
      points: device.reader.points(in: raw))
  }

  private final class Devices: Sendable {
    let all = Mutex<[UInt64: Device]>([:])
  }
}
