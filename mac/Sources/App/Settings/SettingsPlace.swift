import InputCore
import Observation

/// Where the user is in the settings window. The window is let go when it
/// closes, and finds its place again here.
@MainActor @Observable
final class SettingsPlace {
  static let appPage = "app"

  /// The id of a module, or `appPage`.
  var page: String?
  /// What "Try an action" would run.
  var actionToTry = Action.missionControl

  init(page: String?) { self.page = page }
}
