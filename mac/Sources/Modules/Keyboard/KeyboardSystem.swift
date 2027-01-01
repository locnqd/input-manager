import InputCore

/// What this module asks of macOS, or of a made-up one in tests.
public protocol KeyboardSystem: Sendable {
  /// One keyboard can have several. Nil if macOS does not say.
  func services() -> [any KeyboardService]?
  /// Asks only how it stands. The user sees nothing of it.
  var inputMonitoring: InputMonitoring { get }
  /// Lets macOS ask the user, and returns once it has. It asks only once.
  func askForInputMonitoring()
  /// `changed` is called from any thread when a device came or went.
  func watch(_ changed: @escaping @Sendable () -> Void)
  func stopWatching()
  /// Another one after each start of the Mac.
  var startOfTheMac: String { get }
}

/// The permission that macOS wants for changing letters, digits and the like.
public enum InputMonitoring: Sendable {
  case allowed, refused, notDecided
}

/// A part of a keyboard, with a table of its own.
public protocol KeyboardService {
  /// Never used twice until the Mac starts anew.
  var number: UInt64 { get }
  var vendor: Int? { get }
  var product: Int? { get }
  var isBuiltIn: Bool { get }
  var name: String? { get }
  /// Nil if there is something in it that this app does not understand.
  func table() -> [KeyLine]?
  /// Whether macOS took it. It says yes too when it then leaves out a table
  /// with restricted keys.
  func set(_ table: [KeyLine]) -> Bool
  func switchCapsLockOff()
}

/// What settings call a keyboard: "built_in", or the numbers of its maker and
/// its model, such as "05ac:0250". Two of the same model are one to the app.
enum KeyboardID {
  static let builtIn = "built_in"

  /// Nothing if nobody can tell which keyboard it is.
  static func of(_ service: any KeyboardService) -> String? {
    if service.isBuiltIn { return builtIn }
    guard let vendor = service.vendor.flatMap(UInt16.init(exactly:)),
      let product = service.product.flatMap(UInt16.init(exactly:)),
      vendor != 0 || product != 0
    else { return nil }
    return "\(hex(vendor)):\(hex(product))"
  }

  static func isOne(_ text: String) -> Bool {
    if text == builtIn { return true }
    let parts = text.split(separator: ":", omittingEmptySubsequences: false)
    let numbers = parts.compactMap { UInt16($0, radix: 16) }
    return numbers.count == 2 && text == numbers.map(hex).joined(separator: ":")
  }

  private static func hex(_ number: UInt16) -> String {
    let digits = String(number, radix: 16)
    return String(repeating: "0", count: 4 - digits.count) + digits
  }
}
