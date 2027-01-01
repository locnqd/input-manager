import Actions
import ModuleKit
import OldApp
import SettingsStorage

/// The whole settings file as the app reads it. `docs/user/reference/settings-file.md`
/// lists every name.
struct AppSettings: Equatable {
  /// With all that this app does not know, so that it survives a save.
  var file: SettingsSection

  var isEnabled: Bool {
    get { file[section: "app"].flag("enabled") ?? true }
    set { file[section: "app"].set("enabled", to: newValue) }
  }

  var opensAtLogin: Bool {
    get { file[section: "app"].flag("opens_at_login") ?? true }
    set { file[section: "app"].set("opens_at_login", to: newValue) }
  }

  var opensLinksInBackground: Bool {
    get {
      file[section: "actions"].flag("opens_links_in_background")
        ?? ActionSettings().opensLinksInBackground
    }
    set { file[section: "actions"].set("opens_links_in_background", to: newValue) }
  }

  @MainActor func isOn(_ entry: any ModuleEntry) -> Bool {
    entry.isOn(in: file[section: entry.id])
  }

  @MainActor mutating func setModule(_ entry: any ModuleEntry, isOn: Bool) {
    entry.setOn(isOn, in: &file[section: entry.id])
  }
}

extension AppSettings {
  /// The defaults, with every name written out for whoever opens the file.
  @MainActor init(defaultsOf entries: [any ModuleEntry]) {
    self.init(file: SettingsSection())
    isEnabled = isEnabled
    opensAtLogin = opensAtLogin
    opensLinksInBackground = opensLinksInBackground
    for entry in entries {
      file[section: entry.id] = entry.defaults
      setModule(entry, isOn: entry.isOnAtFirst)
    }
  }

  /// The entries that the app cannot use as they are, such as "app.enabled".
  /// `defaults` is the file with the defaults of these modules.
  @MainActor static func unusable(
    in file: SettingsSection, for entries: [any ModuleEntry], defaults: SettingsSection
  ) -> [String] {
    file.ofAnotherKind(than: defaults)
      + entries.flatMap { entry in
        entry.unusable(in: file[section: entry.id]).map { "\(entry.id).\($0)" }
      }
  }

  /// What the user had chosen in MacGesture takes the place of the defaults.
  mutating func take(_ old: OldSettings) {
    old.trackpad.write(to: &file[section: "trackpad"])
    if let isEnabled = old.isEnabled { self.isEnabled = isEnabled }
    if let isOn = old.opensLinksInBackground { opensLinksInBackground = isOn }
    if let isOn = old.reversesWheel { file[section: "mouse"].set("on", to: isOn) }
  }
}
