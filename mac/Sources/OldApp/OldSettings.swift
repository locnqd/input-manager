import Actions
import CoreGraphics
import Foundation
import InputCore
import TrackpadModule

/// What the user had chosen in MacGesture. `docs/user/reference/settings-from-macgesture.md`
/// lists what is taken over.
public struct OldSettings: Sendable {
  public private(set) var trackpad = TrackpadSettings()
  /// Nothing if the user never changed it.
  public private(set) var isEnabled: Bool?
  public private(set) var opensLinksInBackground: Bool?
  public private(set) var reversesWheel: Bool?
  /// What was there, in words for the user, such as "actions for taps".
  public private(set) var found: [String] = []

  /// Only reads: MacGesture may still be in use.
  public static func ofThisUser() -> OldSettings? {
    UserDefaults.standard.persistentDomain(forName: "com.macgesture.app").flatMap(OldSettings.init)
  }

  /// Nothing if none of the values is known.
  public init?(_ values: [String: Any]) {
    let values = OldValues(values: values)
    takeTaps(from: values)
    takeSwipes(from: values)
    takeTapLimits(from: values)
    if let holdsBack = values.flag("blockScrollDuringSwipe") {
      trackpad.core.block_scroll_during_swipes = holdsBack
      found.append("scrolling during swipes")
    }
    opensLinksInBackground = values.flag("openLinksInBackground")
    if opensLinksInBackground != nil { found.append("how links open") }
    reversesWheel = values.flag("invertMouseScrolling")
    if reversesWheel != nil { found.append("the direction of the mouse wheel") }
    isEnabled = values.flag("isEnabled")
    if isEnabled != nil { found.append("whether it is enabled") }
    if found.isEmpty { return nil }
  }

  /// If one tap of a group has an action, the others without one do nothing.
  /// A group without any keeps the defaults.
  private mutating func takeTaps(from values: OldValues) {
    var foundActions = false
    let groups: [(Int, WritableKeyPath<Settings, TapGroup>)] = [
      (3, \.three_finger_taps), (4, \.four_finger_taps), (5, \.five_finger_taps),
    ]
    for (fingers, path) in groups {
      let actions = (1...3).map { values.action("action_\(fingers)finger_\($0)tap") }
      if actions.contains(where: { $0 != nil }) {
        foundActions = true
        trackpad.core[keyPath: path].once = actions[0] ?? .none
        trackpad.core[keyPath: path].twice = actions[1] ?? .none
        trackpad.core[keyPath: path].three_times = actions[2] ?? .none
      }
      if let isOn = values.flag("sequence_\(fingers)finger_enabled") {
        foundActions = true
        trackpad.core[keyPath: path].enabled = isOn
      }
      for count in 1...3 {
        takeShortcut(
          from: values, key: "custom_key_\(fingers)finger_\(count)tap",
          modifiers: "custom_mod_\(fingers)finger_\(count)tap",
          for: .tap(fingers: fingers, count: count))
      }
    }
    if foundActions { found.append("actions for taps") }
  }

  private mutating func takeSwipes(from values: OldValues) {
    var foundActions = false
    let groups: [(Int, WritableKeyPath<Settings, SwipeGroup>)] = [
      (3, \.three_finger_swipes), (4, \.four_finger_swipes),
    ]
    let directions: [(String, Bool, WritableKeyPath<SwipeGroup, Action>)] = [
      ("up", true, \.up), ("down", false, \.down),
    ]
    for (fingers, path) in groups {
      if let isOn = values.flag("swipe_\(fingers)finger_enabled") {
        foundActions = true
        trackpad.core[keyPath: path].enabled = isOn
      }
      for (direction, isUp, action) in directions {
        let name = "swipe_\(fingers)finger_\(direction)"
        if let chosen = values.action("\(name)_action") {
          foundActions = true
          trackpad.core[keyPath: path.appending(path: action)] = chosen
        }
        takeShortcut(
          from: values, key: "\(name)_custom_key", modifiers: "\(name)_custom_mod",
          for: .swipe(fingers: fingers, isUp: isUp))
      }
    }
    if foundActions { found.append("actions for swipes") }
  }

  private mutating func takeShortcut(
    from values: OldValues, key: String, modifiers: String, for gesture: Gesture
  ) {
    guard let shortcut = values.shortcut(key: key, modifiers: modifiers) else { return }
    trackpad.shortcuts[gesture] = shortcut
    let words = "keyboard shortcuts"
    if !found.contains(words) { found.append(words) }
  }

  /// MacGesture counts in seconds.
  private mutating func takeTapLimits(from values: OldValues) {
    let atMostMs = values.number("tapThreshold").map { ($0 * 1000).rounded() }
    let windowMs = values.number("multiTapWindow").map { ($0 * 1000).rounded() }
    let movement = values.number("maxMovement").map { Float($0) }
    guard atMostMs != nil || windowMs != nil || movement != nil else { return }
    if let atMostMs { trackpad.core.tap_at_most_ms = atMostMs }
    if let windowMs { trackpad.core.tap_window_ms = windowMs }
    if let movement { trackpad.core.tap_moves_less_than = movement }
    trackpad.core = trackpad.core.limited
    found.append("what counts as a tap")
  }
}

/// The values as they lie in the preferences. One of the wrong kind counts as
/// missing.
private struct OldValues {
  let values: [String: Any]

  func flag(_ key: String) -> Bool? { (values[key] as? NSNumber)?.boolValue }

  func number(_ key: String) -> Double? {
    (values[key] as? NSNumber)?.doubleValue
  }

  func action(_ key: String) -> Action? {
    (values[key] as? String).flatMap(Action.init(named:))
  }

  /// MacGesture writes -1 for "no key".
  func shortcut(key: String, modifiers: String) -> Shortcut? {
    guard let keyCode = number(key).flatMap({ CGKeyCode(exactly: $0) }) else { return nil }
    let known: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
    let held = number(modifiers).flatMap { UInt64(exactly: $0) } ?? 0
    return Shortcut(keyCode, CGEventFlags(rawValue: held).intersection(known))
  }
}
