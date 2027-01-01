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
    fileprivate let receiver = Mutex<Receiver?>(nil)

    public init() {}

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

  public func start(_ report: @escaping @Sendable (RawTouch) -> Void) {
    player.receiver.withLock { $0 = Player.Receiver(report: report) }
  }

  public func stop() { player.receiver.withLock { $0 = nil } }
}
