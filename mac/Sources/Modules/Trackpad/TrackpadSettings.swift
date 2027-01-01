import Actions
import CoreGraphics
import InputCore
import ModuleKit
import SettingsStorage

/// The section "trackpad" of the settings file: which gestures there are, and
/// what they do. `docs/user/reference/settings-file.md` lists every name.
public struct TrackpadSettings: Sendable {
  public var core = GestureCore.defaultSettings
  /// A gesture can keep its shortcut while it does something else.
  public var shortcuts: [Gesture: Shortcut] = [:]

  /// The defaults.
  public init() {}

  /// What is missing or makes no sense gets its default, and a number beyond
  /// its limits the nearest one within.
  public init(_ section: SettingsSection) {
    for number in Self.numbers { number.read(section[section: number.section], &core) }
    core = core.limited
    core.block_scroll_during_swipes =
      section[section: "scrolling"].flag("held_back_by_swipes") ?? core.block_scroll_during_swipes
    for group in Self.taps {
      let taps = section[section: group.name]
      core[keyPath: group.path].enabled = taps.flag("on") ?? core[keyPath: group.path].enabled
      for (count, name, path) in Self.tapCounts {
        read(
          taps[section: name], group.path.appending(path: path),
          .tap(fingers: group.fingers, count: count))
      }
    }
    for group in Self.swipes {
      let swipes = section[section: group.name]
      core[keyPath: group.path].enabled = swipes.flag("on") ?? core[keyPath: group.path].enabled
      for (isUp, name, path) in Self.directions {
        read(
          swipes[section: name], group.path.appending(path: path),
          .swipe(fingers: group.fingers, isUp: isUp))
      }
    }
  }

  /// Leaves everything else in the section as it is.
  public func write(to section: inout SettingsSection) {
    let limited = core.limited
    for number in Self.numbers { number.write(limited, &section[section: number.section]) }
    section[section: "scrolling"].set("held_back_by_swipes", to: core.block_scroll_during_swipes)
    for group in Self.taps {
      section[section: group.name].set("on", to: core[keyPath: group.path].enabled)
      for (count, name, path) in Self.tapCounts {
        write(
          core[keyPath: group.path.appending(path: path)],
          .tap(fingers: group.fingers, count: count),
          to: &section[section: group.name][section: name])
      }
    }
    for group in Self.swipes {
      section[section: group.name].set("on", to: core[keyPath: group.path].enabled)
      for (isUp, name, path) in Self.directions {
        write(
          core[keyPath: group.path.appending(path: path)],
          .swipe(fingers: group.fingers, isUp: isUp),
          to: &section[section: group.name][section: name])
      }
    }
  }

  /// An action that this app does not know does nothing: something else in its
  /// place would surprise more.
  private mutating func read(
    _ section: SettingsSection, _ action: WritableKeyPath<Settings, Action>, _ gesture: Gesture
  ) {
    if let name = section.text("action") {
      core[keyPath: action] = Action(named: name) ?? .none
    }
    shortcuts[gesture] = Shortcut(section[section: "shortcut"])
  }

  private func write(_ action: Action, _ gesture: Gesture, to section: inout SettingsSection) {
    // The name of an action that this app does not know stays in the file,
    // until the user chooses another.
    let isUnknown = section.text("action").map { Action(named: $0) == nil } ?? false
    if !(isUnknown && action == .none), let name = action.name { section.set("action", to: name) }
    if let shortcut = shortcuts[gesture] {
      shortcut.write(to: &section[section: "shortcut"])
    } else if Shortcut(section[section: "shortcut"]) != nil {
      // One that this app cannot read stays.
      section.remove("shortcut")
    }
  }
}

// MARK: - What cannot be used

extension TrackpadSettings {
  /// Numbers beyond their limits, unknown actions, and shortcuts that are not
  /// understood whole.
  static func unusable(in section: SettingsSection) -> [String] {
    var asWritten = GestureCore.defaultSettings
    for number in numbers { number.read(section[section: number.section], &asWritten) }
    let limited = asWritten.limited
    var found = numbers.filter { $0.differs(asWritten, limited) }
      .map { "\($0.section).\($0.name)" }

    let gestures =
      taps.flatMap { group in tapCounts.map { (group.name, $0.1) } }
      + swipes.flatMap { group in directions.map { (group.name, $0.1) } }
    for (group, name) in gestures {
      let gesture = section[section: group][section: name]
      if let action = gesture.text("action"), Action(named: action) == nil {
        found.append("\(group).\(name).action")
      }
      if gesture.has("shortcut"), !Shortcut.isWhole(gesture[section: "shortcut"]) {
        found.append("\(group).\(name).shortcut")
      }
    }
    return found
  }
}

// MARK: - The names in the file

extension TrackpadSettings {
  struct Taps: Sendable {
    let fingers: Int
    let name: String
    // Key paths to plain fields are safe to share.
    nonisolated(unsafe) let path: WritableKeyPath<Settings, TapGroup>
  }
  struct Swipes: Sendable {
    let fingers: Int
    let name: String
    nonisolated(unsafe) let path: WritableKeyPath<Settings, SwipeGroup>
  }

  static let taps = [
    Taps(fingers: 3, name: "three_finger_taps", path: \.three_finger_taps),
    Taps(fingers: 4, name: "four_finger_taps", path: \.four_finger_taps),
    Taps(fingers: 5, name: "five_finger_taps", path: \.five_finger_taps),
  ]
  static let swipes = [
    Swipes(fingers: 3, name: "three_finger_swipes", path: \.three_finger_swipes),
    Swipes(fingers: 4, name: "four_finger_swipes", path: \.four_finger_swipes),
  ]
  static var tapCounts: [(Int, String, WritableKeyPath<TapGroup, Action>)] {
    [(1, "once", \.once), (2, "twice", \.twice), (3, "three_times", \.three_times)]
  }
  static var directions: [(isUp: Bool, String, WritableKeyPath<SwipeGroup, Action>)] {
    [(true, "up", \.up), (false, "down", \.down)]
  }

  private struct Number {
    let section: String
    let name: String
    let differs: (Settings, Settings) -> Bool
    let read: (SettingsSection, inout Settings) -> Void
    let write: (Settings, inout SettingsSection) -> Void

    init(_ section: String, _ name: String, _ path: WritableKeyPath<Settings, Double>) {
      (self.section, self.name) = (section, name)
      differs = { $0[keyPath: path] != $1[keyPath: path] }
      read = { $1[keyPath: path] = $0.number(name) ?? $1[keyPath: path] }
      write = { $1.set(name, to: $0[keyPath: path]) }
    }

    init(_ section: String, _ name: String, _ path: WritableKeyPath<Settings, Float>) {
      (self.section, self.name) = (section, name)
      differs = { $0[keyPath: path] != $1[keyPath: path] }
      read = { $1[keyPath: path] = $0.number(name).map { Float($0) } ?? $1[keyPath: path] }
      // By way of its text: 0.03 instead of 0.029999999329447746.
      write = { $1.set(name, to: Double($0[keyPath: path].description) ?? .nan) }
    }
  }

  private static var numbers: [Number] {
    [
      Number("taps", "longer_than_ms", \.tap_longer_than_ms),
      Number("taps", "at_most_ms", \.tap_at_most_ms),
      Number("taps", "window_ms", \.tap_window_ms),
      Number("taps", "moves_less_than", \.tap_moves_less_than),
      Number("swipes", "at_least_ms", \.swipe_at_least_ms),
      Number("swipes", "at_most_ms", \.swipe_at_most_ms),
      Number("swipes", "one_report_ms", \.swipe_one_report_ms),
      Number("swipes", "distance", \.swipe_distance),
      Number("swipes", "straightness", \.swipe_straightness),
      Number("swipes", "movement_begins_at", \.swipe_movement_begins_at),
      Number("scrolling", "opening_ms", \.scroll_opening_ms),
      Number("scrolling", "momentum_ms", \.scroll_momentum_ms),
    ]
  }
}

extension Shortcut {
  private static let modifierNames: [(String, CGEventFlags)] = [
    ("command", .maskCommand), ("shift", .maskShift), ("option", .maskAlternate),
    ("control", .maskControl),
  ]

  /// Nothing without a key.
  fileprivate init?(_ section: SettingsSection) {
    guard let number = section.number("key_code"), let keyCode = CGKeyCode(exactly: number) else {
      return nil
    }
    let names = section.texts("modifiers") ?? []
    self.init(
      keyCode,
      CGEventFlags(Self.modifierNames.filter { names.contains($0.0) }.map(\.1)))
  }

  /// Whether nothing gets lost when it is read and written again.
  fileprivate static func isWhole(_ section: SettingsSection) -> Bool {
    var usual = SettingsSection()
    usual.set("modifiers", to: [String]())
    let known = modifierNames.map(\.0)
    return Shortcut(section) != nil && section.ofAnotherKind(than: usual).isEmpty
      && (section.texts("modifiers") ?? []).allSatisfy(known.contains)
  }

  fileprivate func write(to section: inout SettingsSection) {
    section.set("key_code", to: Double(keyCode))
    section.set(
      "modifiers", to: Self.modifierNames.filter { modifiers.contains($0.1) }.map(\.0))
  }
}

extension TrackpadSettings {
  /// What the core gets: a shortcut that nobody recorded is no action.
  var forCore: Settings {
    var actions = ActionSettings()
    actions.customShortcuts = shortcuts
    return actions.forCore(core)
  }
}
