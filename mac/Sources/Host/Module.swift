import InputCore
import SettingsStorage

/// A part of the app that listens to one kind of device. The Host switches it
/// on and off, and is the only one that knows it.
public protocol Module: AnyObject {
  /// The name used in settings and logs, such as "trackpad".
  var id: String { get }
  /// The name in the menu.
  var title: String { get }

  /// Takes over its own section of the settings file. That can happen at any
  /// time, whether the module is on or off.
  func take(_ settings: SettingsSection)

  /// Opens what the module needs. `send` may be called from any thread.
  func start(sending send: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem)

  /// Closes everything again. A module that is off holds no device and no
  /// timer.
  func stop()

  /// Whether the devices that are there now are not the ones that it opened, so
  /// that it has to be started anew. Only asked while it is on. A module that can
  /// take them in without that does so here and says no.
  func hasOtherDevices() -> Bool
}

extension Module {
  /// Many modules have nothing to choose but on and off.
  public func take(_: SettingsSection) {}
  /// Or listen to no device of their own.
  public func hasOtherDevices() -> Bool { false }
}

/// What a module tells the Host.
public enum ModuleEvent: Sendable {
  case touch(TouchReport)
  /// Replaces what the module said before. When it stops, it needs nothing.
  case scrolling(ScrollNeeds)
  /// Something came or went. The Host looks a moment later whether the module has
  /// to be started anew.
  case devicesChanged
  /// The module goes on, but part of what it should do does not work. Nil when
  /// that is over. Replaces what it said before, as does a start. After `stop` a
  /// module may still say what it could not undo, and that it could in the end.
  /// The message may name devices, so the Host keeps it out of the log.
  case trouble(ModuleProblem?)
}

/// What a module needs to be done with scrolling. Who does it is not its
/// business.
public struct ScrollNeeds: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }

  /// The core may ask to hold back scrolling while the module's fingers swipe.
  public static let heldBack = ScrollNeeds(rawValue: 1)
  /// The wheel of a mouse has to scroll the other way round.
  public static let turnedWheel = ScrollNeeds(rawValue: 2)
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

/// Why a module, or a part of it, cannot run, in words for the user.
public struct ModuleProblem: Error, Equatable, Sendable {
  public var message: String
  /// The page of the module in the settings window leads on. To start the module
  /// anew would change nothing.
  public var isSolvedOnPage: Bool

  public init(_ message: String, isSolvedOnPage: Bool = false) {
    self.message = message
    self.isSolvedOnPage = isSolvedOnPage
  }
}
