import Foundation

/// Asks macOS not to slow the app down. App Nap can do that to any app that is
/// not in front and shows nothing new, which is this one at all times. Its
/// timers ring late then, and an action that is late is dropped.
///
/// The Mac and its screen go to sleep as ever.
@MainActor
final class Alertness {
  private var activity: (any NSObjectProtocol)?

  /// Only while a gesture can come: it costs energy.
  var isNeeded: Bool {
    get { activity != nil }
    set {
      guard newValue != isNeeded else { return }
      if newValue {
        activity = ProcessInfo.processInfo.beginActivity(
          options: .userInitiatedAllowingIdleSystemSleep, reason: "Waiting for gestures")
      } else if let activity {
        ProcessInfo.processInfo.endActivity(activity)
        self.activity = nil
      }
    }
  }
}
