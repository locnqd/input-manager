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
    /// Each trackpad, with a number that is new each time it comes.
    fileprivate typealias Trackpads = [UInt64: Int]
    private struct State {
      var there: Trackpads
      var listed: Trackpads
      var opened: Trackpads?
      var timesPlugged = 0
      var timesStarted = 0
    }
    fileprivate let receiver = Mutex<Receiver?>(nil)
    fileprivate let watcher = Mutex<Watcher?>(nil)
    private let interruption = Mutex<Watcher?>(nil)
    private let state: Mutex<State>

    public init(trackpads: Set<UInt64> = [1]) {
      let there = Trackpads(uniqueKeysWithValues: trackpads.map { ($0, 0) })
      state = Mutex(State(there: there, listed: there))
    }

    public var timesStarted: Int { state.withLock { $0.timesStarted } }
    public var there: Set<UInt64> { state.withLock { Set($0.there.keys) } }
    public var isThere: Bool { !there.isEmpty }

    /// A trackpad comes or goes. One that is there already is another one now.
    /// macOS tells of it at once. A list that is `late` shows it after
    /// `catchUp`.
    public func plug(_ trackpad: UInt64 = 1, isThere: Bool, late: Bool = false) {
      state.withLock {
        $0.timesPlugged += 1
        $0.there[trackpad] = isThere ? $0.timesPlugged : nil
      }
      if !late { catchUp() }
      notice()
    }

    /// macOS says that something came or went.
    public func notice() { watcher.withLock { $0 }?.changed() }

    public func catchUp() { state.withLock { $0.listed = $0.there } }

    public var isOpen: Bool { receiver.withLock { $0 != nil } }
    /// Those that are there and were not replaced since they were opened.
    public var heard: Set<UInt64> {
      state.withLock { state in
        Set((state.opened ?? [:]).filter { state.there[$0.key] == $0.value }.keys)
      }
    }

    /// Happens once, after the next start has looked which trackpads there are.
    public func duringTheNextStart(_ happen: @escaping @Sendable () -> Void) {
      interruption.withLock { $0 = Watcher(changed: happen) }
    }

    public var hasOthers: Bool { state.withLock { $0.opened != $0.listed } }
    /// Whether there is one.
    fileprivate func open() -> Bool {
      let isThere = state.withLock { state in
        guard !state.listed.isEmpty else { return false }
        state.timesStarted += 1
        state.opened = state.listed
        return true
      }
      let interruption = interruption.withLock { $0.take() }
      interruption?.changed()
      return isThere
    }
    fileprivate func close() {
      state.withLock { $0.opened = nil }
      receiver.withLock { $0 = nil }
    }

    /// Hands in one report. `recordLength` is that of macOS 27.3. A trackpad that
    /// is not opened cannot be heard.
    public func touch(_ touch: TouchReport, recordLength: Int = 96) {
      guard heard.contains(touch.device) else { return }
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
    guard player.open() else { throw ModuleProblem("No trackpad found") }
    player.receiver.withLock { $0 = Player.Receiver(report: report) }
  }

  public func stop() { player.close() }
  public func hasOtherDevices() -> Bool { player.hasOthers }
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
