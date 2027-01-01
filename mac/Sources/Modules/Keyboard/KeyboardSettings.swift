import InputCore
import SettingsStorage

/// The section "keyboard" of the settings file, as this module reads it.
struct KeyboardSettings: Equatable {
  struct Keyboard: Equatable {
    var name: String?
    /// In the order of the keys.
    var changes: [KeyChange] = []
  }

  private static let part = "key_changes"

  /// By the id of the keyboard.
  private(set) var keyboards: [String: Keyboard] = [:]
  var changes: [String: [KeyChange]] { keyboards.mapValues(\.changes) }

  init(_ section: SettingsSection) {
    let all = section[section: Self.part][section: "keyboards"]
    for id in all.names where KeyboardID.isOne(id) {
      let keys = all[section: id][section: "keys"]
      let changes = keys.names.compactMap { KeyChange(from: $0, to: keys.text($0)) }
      keyboards[id] = Keyboard(
        name: all[section: id].text("name"), changes: changes.sorted { $0.from < $1.from })
    }
  }

  static var defaults: SettingsSection {
    var section = SettingsSection()
    section[section: part][section: "keyboards"] = SettingsSection()
    return section
  }

  static func isOn(in section: SettingsSection) -> Bool? { section[section: part].flag("on") }
  static func setOn(_ isOn: Bool, in section: inout SettingsSection) {
    section[section: part].set("on", to: isOn)
  }

  /// What cannot be used as it is, such as
  /// "key_changes.keyboards.05ac:0250.keys.no_such_key".
  static func unusable(in section: SettingsSection) -> [String] {
    let all = section[section: part][section: "keyboards"]
    return all.names.flatMap { id -> [String] in
      guard KeyboardID.isOne(id), all.isSection(id) else { return [id] }
      let keyboard = all[section: id]
      var wrong: [String] = []
      if keyboard.has("name"), keyboard.text("name") == nil { wrong.append("name") }
      if keyboard.has("keys"), !keyboard.isSection("keys") { wrong.append("keys") }
      let keys = keyboard[section: "keys"]
      wrong += keys.names.filter { KeyChange(from: $0, to: keys.text($0)) == nil }
        .map { "keys.\($0)" }
      return wrong.map { "\(id).\($0)" }
    }
    .map { "\(part).keyboards.\($0)" }
  }

  /// Takes out the change of `old`, if there is one, and puts in `new`. Anything
  /// else that stands there stays.
  static func change(
    _ keyboard: KeyboardStatus.Keyboard, _ old: Key?, to new: KeyChange?,
    in section: inout SettingsSection
  ) {
    var all = section[section: part][section: "keyboards"]
    var entry = all[section: keyboard.id]
    if let old { entry[section: "keys"].remove(old.name) }
    if let new {
      entry[section: "keys"].set(new.from.name, to: new.to.name)
      entry.set("name", to: keyboard.name)
    }
    let isEmpty =
      entry[section: "keys"].names.isEmpty
      && entry.names.allSatisfy {
        ["name", "keys"].contains($0)
      }
    if isEmpty { all.remove(keyboard.id) } else { all[section: keyboard.id] = entry }
    section[section: part][section: "keyboards"] = all
  }
}

extension KeyChange {
  /// Nothing if one is unknown, or if it would change nothing.
  fileprivate init?(from: String, to: String?) {
    guard let from = Key(named: from), let to = to.flatMap(Key.init(named:)), from != to else {
      return nil
    }
    self.init(from: from, to: to)
  }
}
