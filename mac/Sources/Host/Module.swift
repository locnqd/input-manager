import InputCore

/// A part of the app that listens to one kind of device. The Host switches it
/// on and off, and is the only one that knows it.
public protocol Module: AnyObject {
  /// The name used in settings and logs, such as "trackpad".
  var id: String { get }
  /// The name in the menu.
  var title: String { get }

  /// Opens what the module needs. `send` may be called from any thread.
  func start(sending send: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem)

  /// Closes everything again. A module that is off holds no device, no event
  /// tap and no timer.
  func stop()
}

/// What a module tells the Host.
public enum ModuleEvent: Sendable {
  case touch(TouchReport)
}

/// A trackpad reported its fingers.
public struct TouchReport: Sendable {
  /// By the clock of the Host.
  public var atMs: Double
  public var device: UInt64
  public var fingers: Int32
  public var points: [Point]

  public init(atMs: Double, device: UInt64, fingers: Int32, points: [Point]) {
    self.atMs = atMs
    self.device = device
    self.fingers = fingers
    self.points = points
  }
}

/// Why a module cannot run, in words for the user.
public struct ModuleProblem: Error, Equatable, Sendable {
  public var message: String

  public init(_ message: String) {
    self.message = message
  }
}
