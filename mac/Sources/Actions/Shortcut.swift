import Carbon.HIToolbox
import CoreGraphics
import InputCore

/// A key with its modifiers.
public struct Shortcut: Equatable, Sendable {
  public var keyCode: CGKeyCode
  public var modifiers: CGEventFlags

  public init(_ keyCode: CGKeyCode, _ modifiers: CGEventFlags) {
    self.keyCode = keyCode
    self.modifiers = modifiers
  }

  init(_ keyCode: Int, _ modifiers: CGEventFlags) {
    self.init(CGKeyCode(keyCode), modifiers)
  }

  static let copy = Shortcut(kVK_ANSI_C, .maskCommand)

  /// The shortcut behind an action, for those that are nothing more.
  static func of(_ action: Action) -> Shortcut? {
    switch action {
    case .closeTab: Shortcut(kVK_ANSI_W, .maskCommand)
    case .newTab: Shortcut(kVK_ANSI_T, .maskCommand)
    case .reopenTab: Shortcut(kVK_ANSI_T, [.maskCommand, .maskShift])
    case .refreshPage: Shortcut(kVK_ANSI_R, .maskCommand)
    case .copy: copy
    case .paste: Shortcut(kVK_ANSI_V, .maskCommand)
    case .undo: Shortcut(kVK_ANSI_Z, .maskCommand)
    case .spotlight: Shortcut(kVK_Space, .maskCommand)
    default: nil
    }
  }
}
