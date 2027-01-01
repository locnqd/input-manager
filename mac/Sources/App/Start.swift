import ModuleKit
import OldApp
import SettingsStorage

/// The settings that the app begins with, and what the user should know about
/// them.
@MainActor
struct Start {
  let keeper: SettingsKeeper
  let news: StartNews?

  /// `oldSettings` is asked only if there is no settings file yet.
  init(
    file: SettingsFile, entries: [any ModuleEntry], oldSettings: () -> OldSettings?
  ) {
    let defaults = AppSettings(defaultsOf: entries)
    var old: OldSettings?
    keeper = SettingsKeeper(file: file, defaults: defaults.file) {
      old = oldSettings()
      var settings = defaults
      if let old { settings.take(old) }
      return settings.file
    }
    news =
      switch keeper.start {
      case .afterBrokenFile(let name): .keptBrokenFile(name: name)
      case .first: old.map { .tookOver(found: $0.found, wasEnabled: $0.isEnabled ?? true) }
      case .usual: nil
      }
  }
}
