import Actions
import Carbon.HIToolbox
import CoreGraphics
import InputCore

/// What each prompt of `touches.jsonl` does, and what the test window holds
/// afterwards.
struct Step {
  var prompt: Int
  var does: String
  var expects: String
  var usesClipboard = false

  static let all = [
    Step(prompt: 1, does: "3-finger tap types 5", expects: "5"),
    Step(prompt: 2, does: "4-finger tap undoes it", expects: ""),
    Step(prompt: 3, does: "both, 30 ms apart", expects: ""),
    Step(prompt: 4, does: "5-finger tap types 5 after the tap window", expects: "5"),
    Step(prompt: 5, does: "3 fingers up select all", expects: "5"),
    Step(prompt: 6, does: "4 fingers up copy", expects: "5", usesClipboard: true),
    Step(prompt: 7, does: "4 fingers down paste over it", expects: "5", usesClipboard: true),
    Step(prompt: 8, does: "and once more", expects: "55", usesClipboard: true),
  ]

  /// What the run copies.
  static let typed = "5"
  /// A digit, because keyboards for some languages turn letters into others.
  static let digit = Shortcut(CGKeyCode(kVK_ANSI_5), [])
  /// A key that no app uses, for the test of the guard itself.
  static let harmless = Shortcut(CGKeyCode(kVK_F19), [])

  static var settings: Settings {
    var settings = GestureCore.defaultSettings
    let nothing = Action.none
    settings.three_finger_taps = TapGroup(
      enabled: true, once: .customShortcut, twice: nothing, three_times: nothing)
    settings.four_finger_taps = TapGroup(
      enabled: true, once: .undo, twice: nothing, three_times: nothing)
    settings.five_finger_taps = TapGroup(
      enabled: true, once: .customShortcut, twice: .undo, three_times: nothing)
    settings.three_finger_swipes = SwipeGroup(enabled: true, up: .customShortcut, down: nothing)
    settings.four_finger_swipes = SwipeGroup(enabled: true, up: .copy, down: .paste)
    return settings
  }

  static var shortcuts: [Gesture: Shortcut] {
    [
      .tap(fingers: 3, count: 1): digit,
      .tap(fingers: 5, count: 1): digit,
      .swipe(fingers: 3, isUp: true): Shortcut(CGKeyCode(kVK_ANSI_A), .maskCommand),
    ]
  }
}
