import CInputCore

/// The numbers and choices that the core follows. `core/src/settings.rs`
/// explains each one. A custom shortcut without a key has to be handed in as
/// `INPUT_CORE_ACTION_NONE`.
public typealias Settings = InputCoreSettings
public typealias TapGroup = InputCoreTapGroup
public typealias SwipeGroup = InputCoreSwipeGroup

/// Where one finger is. 0,0 is the corner on the left, near the user; 1,1 the
/// one on the right, far away.
public typealias Point = InputCorePoint

/// The Rust core. It recognises gestures in what the trackpad reports.
///
/// Use it from one thread at a time, and hand in events in their order. All
/// times are in milliseconds and come from the same clock.
///
/// Before you let go of a core, unblock scrolling: the next one does not know
/// what this one blocked. It also takes fingers that are already down for a new
/// touch, so leave out that touch until all fingers are up.
public final class GestureCore {
  public enum Failure: Error {
    /// The settings hold an action that the core does not know.
    case unknownAction
    /// The core met a fault of its own. Unblock scrolling, throw this core
    /// away and make a new one.
    case broken
  }

  public static var defaultSettings: Settings { input_core_default_settings() }

  private let core: OpaquePointer

  public init(settings: Settings = GestureCore.defaultSettings) throws {
    var settings = settings
    guard let core = input_core_create(&settings) else { throw Failure.unknownAction }
    self.core = core
  }

  deinit {
    input_core_free(core)
  }

  /// A trackpad reported its fingers.
  public func touch(
    atMs: Double, device: UInt64, fingers: Int32, points: [Point]
  ) throws -> [Command] {
    try answer { commands, count in
      input_core_touch(
        core, atMs, device, fingers, points, points.count, commands, count)
    }
  }

  /// The time that `Command.wake` asked for is over.
  public func wake(atMs: Double) throws -> [Command] {
    try answer { commands, count in
      input_core_wake(core, atMs, commands, count)
    }
  }

  private func answer(
    _ ask: (UnsafeMutablePointer<InputCoreCommand>, UnsafeMutablePointer<Int>) -> InputCoreStatus
  ) throws -> [Command] {
    let most = Int(INPUT_CORE_MOST_COMMANDS)
    return try withUnsafeTemporaryAllocation(of: InputCoreCommand.self, capacity: most) { room in
      var count = 0
      // There is always room, so `baseAddress` is there too.
      guard ask(room.baseAddress!, &count) == INPUT_CORE_OK else { throw Failure.broken }
      return room[..<count].compactMap(Command.init)
    }
  }
}
