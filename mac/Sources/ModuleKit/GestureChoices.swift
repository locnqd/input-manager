import Actions
import InputCore

/// Which gestures there are, and what they do.
public struct GestureChoices: Sendable {
  public var core = GestureCore.defaultSettings
  public var shortcuts: [Gesture: Shortcut] = [:]

  public init() {}
}
