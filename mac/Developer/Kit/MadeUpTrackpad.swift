import Foundation
import Host
import InputCore
import Synchronization
import TrackpadModule

/// Stands in for the real trackpad: turns touches from a file into the records
/// that macOS would hand over. The real trackpad stays closed.
public final class MadeUpTrackpad: TouchSource {
  /// The other end, for the one who plays.
  public final class Player: Sendable {
    fileprivate struct Receiver: Sendable {
      let report: @Sendable (RawTouch) -> Void
    }
    fileprivate struct Watcher: Sendable { let changed: @Sendable () -> Void }
    fileprivate let receiver = Mutex<Receiver?>(nil)
    fileprivate let watcher = Mutex<Watcher?>(nil)
    fileprivate let starts = Mutex(0)
    private let plugged = Mutex(true)

    public init() {}

    public var timesStarted: Int { starts.withLock { $0 } }
    public var isThere: Bool { plugged.withLock { $0 } }
    /// The trackpad comes or goes, or is another one now.
    public func plug(isThere: Bool) {
      plugged.withLock { $0 = isThere }
      watcher.withLock { $0 }?.changed()
    }

    public var isOpen: Bool { receiver.withLock { $0 != nil } }

    /// Hands in one report. `recordLength` is that of macOS 27.3.
    public func touch(_ touch: TouchReport, recordLength: Int = 96) {
      let count = touch.points.count
      withUnsafeTemporaryAllocation(byteCount: max(1, count) * recordLength, alignment: 8) { room in
        room.initializeMemory(as: UInt8.self, repeating: 0)
        for (index, point) in touch.points.enumerated() {
          let record = index * recordLength
          room.storeBytes(
            of: Int32(truncatingIfNeeded: Int64(exactly: touch.atMs.rounded()) ?? 0),
            toByteOffset: record, as: Int32.self)
          room.storeBytes(of: touch.atMs / 1000, toByteOffset: record + 8, as: Double.self)
          room.storeBytes(of: point.x, toByteOffset: record + 32, as: Float.self)
          room.storeBytes(of: point.y, toByteOffset: record + 36, as: Float.self)
        }
        receiver.withLock { $0 }?.report(
          RawTouch(
            device: touch.device, contacts: count > 0 ? UnsafeRawPointer(room.baseAddress) : nil,
            count: touch.fingers, seconds: touch.atMs / 1000))
      }
    }
  }

  private let player: Player

  public init(player: Player) { self.player = player }

  public func start(_ report: @escaping @Sendable (RawTouch) -> Void) throws(ModuleProblem) {
    guard player.isThere else { throw ModuleProblem("No trackpad found") }
    player.starts.withLock { $0 += 1 }
    player.receiver.withLock { $0 = Player.Receiver(report: report) }
  }

  public func stop() { player.receiver.withLock { $0 = nil } }
}

/// Tells when the made-up trackpad comes or goes.
public final class MadeUpDeviceWatch: DeviceWatching {
  private let player: MadeUpTrackpad.Player
  public init(player: MadeUpTrackpad.Player) { self.player = player }
  public func start(_ changed: @escaping @Sendable () -> Void) {
    player.watcher.withLock { $0 = MadeUpTrackpad.Player.Watcher(changed: changed) }
  }
  public func stop() { player.watcher.withLock { $0 = nil } }
}
