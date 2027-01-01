import Actions
import Foundation
import InputCore
import SettingsStorage
import Testing

@testable import TrackpadModule

private func section(_ json: String) throws -> SettingsSection {
  try JSONDecoder().decode(SettingsSection.self, from: Data(json.utf8))
}

/// The structures of the core come from C and cannot be compared themselves.
private func text(_ settings: InputCore.Settings) -> String { String(describing: settings) }

struct TrackpadSettingsTests {
  @Test func anEmptySectionIsTheDefaults() {
    let settings = TrackpadSettings(SettingsSection())
    #expect(text(settings.core) == text(GestureCore.defaultSettings))
    #expect(settings.shortcuts.isEmpty)
  }

  @Test func whatIsWrittenIsReadAgain() {
    var settings = TrackpadSettings()
    settings.core.three_finger_taps = TapGroup(
      enabled: false, once: .copy, twice: .customShortcut, three_times: .none)
    settings.core.four_finger_swipes = SwipeGroup(enabled: true, up: .launchpad, down: .none)
    settings.core.tap_window_ms = 415
    settings.core.tap_moves_less_than = 0.07
    settings.core.swipe_distance = 0.3
    settings.core.scroll_momentum_ms = 100
    settings.core.block_scroll_during_swipes = false
    settings.shortcuts = [
      .tap(fingers: 3, count: 2): Shortcut(40, [.maskCommand, .maskAlternate, .maskControl]),
      // It is kept although the swipe does something else.
      .swipe(fingers: 4, isUp: true): Shortcut(0, []),
    ]
    var section = SettingsSection()
    settings.write(to: &section)
    let again = TrackpadSettings(section)
    #expect(text(again.core) == text(settings.core))
    #expect(again.shortcuts == settings.shortcuts)
  }

  @Test func aShortcutThatCannotBeReadStays() throws {
    let before = try section(
      #"{"four_finger_taps": {"once": {"shortcut": {"key": "F21", "modifiers": ["hyper"]}}}}"#)
    var after = before
    var settings = TrackpadSettings(before)
    settings.core.tap_window_ms = 300
    settings.write(to: &after)
    let path = { (all: SettingsSection) in
      all[section: "four_finger_taps"][section: "once"][section: "shortcut"]
    }
    #expect(path(after) == path(before))
  }

  @Test func numbersLookAsTyped() {
    var section = SettingsSection()
    TrackpadSettings().write(to: &section)
    #expect(section[section: "taps"].number("moves_less_than") == 0.03)
  }

  @Test func aNumberBeyondItsLimitsGetsTheNearestOne() throws {
    let settings = TrackpadSettings(
      try section(#"{"taps": {"at_most_ms": 1, "window_ms": 99999, "moves_less_than": -1}}"#))
    #expect(settings.core.tap_at_most_ms == 50)
    #expect(settings.core.tap_window_ms == 1000)
    #expect(settings.core.tap_moves_less_than == 0.005)
  }

  @Test func whatIsOfTheWrongKindGetsItsDefault() throws {
    let settings = TrackpadSettings(
      try section(
        """
        {"taps": 5, "scrolling": {"held_back_by_swipes": "no"},
         "three_finger_taps": {"on": 1, "once": "copy", "twice": {"action": 3}},
         "four_finger_taps": {"once": {"shortcut": {"key_code": 70000}}},
         "five_finger_taps": {"once": {"shortcut": {"key_code": 1.5, "modifiers": ["command"]}}}}
        """))
    #expect(text(settings.core) == text(GestureCore.defaultSettings))
    #expect(settings.shortcuts.isEmpty)
  }

  /// What is of another kind than the default, the app finds itself.
  @Test @MainActor func whatCannotBeUsedIsNamed() throws {
    let found = TrackpadSettings.unusable(
      in: try section(
        """
        {"taps": {"at_most_ms": 1, "window_ms": 300, "moves_less_than": 0.0312345678},
         "swipes": {"straightness": 11},
         "three_finger_taps": {"once": {"action": "make_coffee"}, "twice": {"action": "copy"}},
         "four_finger_taps": {
           "once": {"shortcut": {"key_code": 40, "modifiers": ["shift", "command"]}},
           "twice": {"shortcut": {"key_code": 40, "modifiers": ["hyper"]}},
           "three_times": {"shortcut": {"key_code": "40"}}},
         "four_finger_swipes": {
           "up": {"shortcut": {"key_code": 40}},
           "down": {"shortcut": {"key_code": 40, "modifiers": ["shift", 1]}}}}
        """))
    #expect(
      found == [
        "taps.at_most_ms", "swipes.straightness", "three_finger_taps.once.action",
        "four_finger_taps.twice.shortcut", "four_finger_taps.three_times.shortcut",
        "four_finger_swipes.down.shortcut",
      ])
    #expect(TrackpadSettings.unusable(in: TrackpadEntry().defaults) == [])
  }

  /// The key alone would do something else.
  @Test(arguments: [#"["cmd"]"#, #"["command", "hyper"]"#, #""command""#, "[1]"])
  func aShortcutWithAnUnknownModifierDoesNothing(modifiers: String) throws {
    let settings = TrackpadSettings(
      try section(
        """
        {"three_finger_taps": {"once": {
          "action": "custom_shortcut", "shortcut": {"key_code": 13, "modifiers": \(modifiers)}}}}
        """))
    #expect(settings.shortcuts.isEmpty)
    #expect(settings.forCore.three_finger_taps.once == .none)
  }

  /// A newer app may know more of them.
  @Test func anUnknownActionDoesNothingAndKeepsItsName() throws {
    var section = try section(
      #"{"three_finger_taps": {"once": {"action": "make_coffee", "strength": 3}}}"#)
    var settings = TrackpadSettings(section)
    #expect(settings.core.three_finger_taps.once == .none)

    settings.core.tap_window_ms = 400
    settings.write(to: &section)
    let once = section[section: "three_finger_taps"][section: "once"]
    #expect(once.text("action") == "make_coffee")
    #expect(once.number("strength") == 3)

    settings.core.three_finger_taps.once = .copy
    settings.write(to: &section)
    #expect(TrackpadSettings(section).core.three_finger_taps.once == .copy)
    #expect(section[section: "three_finger_taps"][section: "once"].number("strength") == 3)
  }
}
