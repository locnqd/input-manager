import Actions
import AppKit

import class Host.Host

/// Tells the Host when the Mac sleeps or wakes up, and when another user takes
/// over the screen.
@MainActor
final class SystemWatch {
  private let center: NotificationCenter
  private var observers: [any NSObjectProtocol] = []

  init(host: Host, actions: ActionQueue, center: NotificationCenter) {
    self.center = center
    on(NSWorkspace.willSleepNotification) {
      actions.dropWaiting()
      host.forgetEverything()
    }
    // The trackpads may be others now.
    on(NSWorkspace.didWakeNotification) { Task { await host.restartModules() } }
    on(NSWorkspace.sessionDidResignActiveNotification) {
      actions.dropWaiting()
      host.setAway(true)
    }
    on(NSWorkspace.sessionDidBecomeActiveNotification) { host.setAway(false) }
  }

  isolated deinit {
    for observer in observers { center.removeObserver(observer) }
  }

  private func on(_ name: Notification.Name, _ act: @escaping @Sendable () -> Void) {
    observers.append(
      center.addObserver(forName: name, object: nil, queue: .main) { _ in act() })
  }
}
