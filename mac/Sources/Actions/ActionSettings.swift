import InputCore

/// The choices that only matter once an action runs. The core does not know
/// them.
public struct ActionSettings: Sendable {
  /// Each gesture can have a shortcut of its own for "custom_shortcut".
  public var customShortcuts: [Gesture: Shortcut] = [:]
  /// Leave the current tab or app in front when a link opens.
  public var opensLinksInBackground = false

  public init() {}
}

extension ActionSettings {
  /// The settings for the core. A gesture set to "custom_shortcut" without a
  /// shortcut does nothing: the core has to know, or it would wait for a second
  /// tap that leads nowhere.
  public func forCore(_ settings: Settings) -> Settings {
    var settings = settings
    func clear(_ action: inout Action, _ gesture: Gesture) {
      if action == .customShortcut, customShortcuts[gesture] == nil { action = .none }
    }
    func clear(_ taps: inout TapGroup, fingers: Int) {
      clear(&taps.once, .tap(fingers: fingers, count: 1))
      clear(&taps.twice, .tap(fingers: fingers, count: 2))
      clear(&taps.three_times, .tap(fingers: fingers, count: 3))
    }
    func clear(_ swipes: inout SwipeGroup, fingers: Int) {
      clear(&swipes.up, .swipe(fingers: fingers, isUp: true))
      clear(&swipes.down, .swipe(fingers: fingers, isUp: false))
    }
    clear(&settings.three_finger_taps, fingers: 3)
    clear(&settings.four_finger_taps, fingers: 4)
    clear(&settings.five_finger_taps, fingers: 5)
    clear(&settings.three_finger_swipes, fingers: 3)
    clear(&settings.four_finger_swipes, fingers: 4)
    return settings
  }
}
