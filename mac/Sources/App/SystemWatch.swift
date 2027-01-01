import AppKit

/// Tells the app when the Mac sleeps or wakes up, and when another user takes
/// over the screen.
@MainActor
final class SystemWatch {
  private let center: NotificationCenter
  private var observers: [any NSObjectProtocol] = []

  init(model: AppModel, center: NotificationCenter) {
    self.center = center
    on(NSWorkspace.willSleepNotification) { [weak model] in model?.macFallsAsleep() }
    on(NSWorkspace.didWakeNotification) { [weak model] in model?.macWokeUp() }
    on(NSWorkspace.sessionDidResignActiveNotification) { [weak model] in model?.setAway(true) }
    on(NSWorkspace.sessionDidBecomeActiveNotification) { [weak model] in model?.setAway(false) }
  }

  isolated deinit {
    for observer in observers { center.removeObserver(observer) }
  }

  private func on(_ name: Notification.Name, _ act: @escaping @MainActor @Sendable () -> Void) {
    observers.append(
      center.addObserver(forName: name, object: nil, queue: .main) { _ in
        MainActor.assumeIsolated(act)
      })
  }
}
