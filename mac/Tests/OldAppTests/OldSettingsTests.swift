import Actions
import CoreGraphics
import Foundation
import InputCore
import OldApp
import Testing

/// The structures of the core come from C and cannot be compared themselves.
private func text(_ group: some Any) -> String { String(describing: group) }

/// The values are made up. No test opens the preferences of MacGesture.
struct OldSettingsTests {
  /// What MacGesture writes once the user has changed everything.
  private let full: [String: Any] = [
    "isEnabled": true,
    "sequenceConfigVersion": 2,
    "sequence_3finger_enabled": true,
    "action_3finger_1tap": "middle_click",
    "action_3finger_2tap": "custom_shortcut",
    "action_3finger_3tap": "none",
    "custom_key_3finger_2tap": 40,
    "custom_mod_3finger_2tap": NSNumber(value: CGEventFlags([.maskCommand, .maskShift]).rawValue),
    "custom_key_3finger_1tap": -1,
    "sequence_4finger_enabled": false,
    "action_4finger_1tap": "copy",
    "action_4finger_2tap": "new_tab",
    "action_4finger_3tap": "refresh_page",
    "sequence_5finger_enabled": true,
    "action_5finger_1tap": "launchpad",
    "action_5finger_2tap": "right_click",
    "action_5finger_3tap": "spotlight",
    "swipe_3finger_enabled": true,
    "swipe_3finger_up_action": "custom_shortcut",
    "swipe_3finger_up_custom_key": 49,
    "swipe_3finger_up_custom_mod": NSNumber(value: CGEventFlags.maskControl.rawValue),
    "swipe_3finger_down_action": "refresh_page",
    "swipe_4finger_enabled": false,
    "swipe_4finger_up_action": "copy",
    "swipe_4finger_down_action": "spotlight",
    "tapThreshold": 0.18,
    "maxMovement": 0.05,
    "multiTapWindow": 0.42,
    "blockScrollDuringSwipe": false,
    "openLinksInBackground": true,
    "invertMouseScrolling": true,
  ]

  @Test func everythingIsTakenOver() throws {
    let old = try #require(OldSettings(full))
    let core = old.trackpad.core
    #expect(
      text(core.three_finger_taps)
        == text(
          TapGroup(enabled: true, once: .middleClick, twice: .customShortcut, three_times: .none)))
    #expect(
      text(core.four_finger_taps)
        == text(TapGroup(enabled: false, once: .copy, twice: .newTab, three_times: .refreshPage)))
    #expect(
      text(core.five_finger_taps)
        == text(
          TapGroup(enabled: true, once: .launchpad, twice: .rightClick, three_times: .spotlight)))
    #expect(
      text(core.three_finger_swipes)
        == text(SwipeGroup(enabled: true, up: .customShortcut, down: .refreshPage)))
    #expect(
      text(core.four_finger_swipes) == text(SwipeGroup(enabled: false, up: .copy, down: .spotlight))
    )
    #expect(core.tap_at_most_ms == 180)
    #expect(core.tap_window_ms == 420)
    #expect(core.tap_moves_less_than == 0.05)
    #expect(!core.block_scroll_during_swipes)
    #expect(
      old.trackpad.shortcuts == [
        .tap(fingers: 3, count: 2): Shortcut(40, [.maskCommand, .maskShift]),
        .swipe(fingers: 3, isUp: true): Shortcut(49, .maskControl),
      ])
    #expect(old.isEnabled == true)
    #expect(old.opensLinksInBackground == true)
    #expect(old.reversesWheel == true)
    #expect(
      old.found == [
        "keyboard shortcuts", "actions for taps", "actions for swipes", "what counts as a tap",
        "scrolling during swipes", "how links open", "the direction of the mouse wheel",
        "whether it is enabled",
      ])
  }

  @Test func whatIsMissingKeepsItsDefault() throws {
    let old = try #require(
      OldSettings(["action_4finger_2tap": "new_tab", "multiTapWindow": 0.4]))
    let defaults = GestureCore.defaultSettings
    #expect(text(old.trackpad.core.three_finger_taps) == text(defaults.three_finger_taps))
    #expect(old.trackpad.core.four_finger_taps.once == .none, "MacGesture shows it that way too")
    #expect(old.trackpad.core.four_finger_taps.twice == .newTab)
    #expect(text(old.trackpad.core.four_finger_swipes) == text(defaults.four_finger_swipes))
    #expect(old.trackpad.core.tap_window_ms == 400)
    #expect(old.trackpad.core.tap_at_most_ms == defaults.tap_at_most_ms)
    #expect(old.isEnabled == nil && old.reversesWheel == nil)
    #expect(old.found == ["actions for taps", "what counts as a tap"])
  }

  @Test func nonsenseIsLeftOut() throws {
    let old = try #require(
      OldSettings([
        "isEnabled": "perhaps",
        "action_3finger_1tap": "make_coffee",
        "action_4finger_1tap": 7,
        "action_5finger_1tap": "copy",
        "custom_key_3finger_1tap": 1e300,
        "custom_key_4finger_1tap": "K",
        "custom_key_5finger_1tap": 11,
        "custom_mod_5finger_1tap": -4,
        "tapThreshold": -3,
        "maxMovement": Double.nan,
        "multiTapWindow": 1e300,
        "openLinksInBackground": [1, 2],
      ]))
    let defaults = GestureCore.defaultSettings
    #expect(old.isEnabled == nil && old.opensLinksInBackground == nil)
    #expect(text(old.trackpad.core.three_finger_taps) == text(defaults.three_finger_taps))
    #expect(old.trackpad.core.five_finger_taps.once == .copy)
    #expect(old.trackpad.shortcuts == [.tap(fingers: 5, count: 1): Shortcut(11, [])])
    #expect(old.trackpad.core.tap_at_most_ms == 50)
    #expect(old.trackpad.core.tap_moves_less_than == defaults.tap_moves_less_than)
    #expect(old.trackpad.core.tap_window_ms == 1000)
  }

  /// MacGesture calls 1.0 "Disabled". Here the limit is half of the trackpad.
  @Test func anyMovementBecomesTheMostThatIsAllowed() throws {
    #expect(
      try #require(OldSettings(["maxMovement": 1.0])).trackpad.core.tap_moves_less_than == 0.5)
  }

  @Test func whatIsNotFromMacGestureCountsAsNothing() {
    #expect(OldSettings([:]) == nil)
    #expect(OldSettings(["NSWindow Frame main": "0 0 10 10", "sequenceConfigVersion": 2]) == nil)
  }
}
