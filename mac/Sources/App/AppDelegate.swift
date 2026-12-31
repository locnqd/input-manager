import Actions
import AppKit
import Host
import InputCore
import MouseModule
import ScrollGate
import TrackpadModule
import os

import class Host.Host  // Foundation has a Host too.

/// Puts the parts together, and takes them down when the app quits.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private let permission = Permission()
  /// The defaults, until there is a window to change them.
  private let actionSettings = ActionSettings()
  private lazy var actions = ActionQueue(desktop: MacDesktop(), settings: actionSettings)
  private var host: Host?
  private var menu: StatusMenu?

  private var isEnabled = true
  private var status = HostStatus(isEnabled: false, modules: [])

  func applicationDidFinishLaunching(_: Notification) {
    let menu = StatusMenu { [weak self] in self?.obey($0) }
    menu.willOpen = { [weak self] in self?.permission.check() }
    self.menu = menu

    let actions = actions
    let settings = actionSettings.forCore(GestureCore.defaultSettings)
    let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "input-manager", category: "host")
    let host = Host(
      makeCore: { try GestureCore(settings: settings) },
      runAction: { actions.run($0, for: $1) },
      scrollGate: ScrollGate(),
      statusChanged: { [weak self] status in
        Task { @MainActor in self?.show(status) }
      },
      // The Host only names gestures, actions and modules.
      log: { log.info("\($0, privacy: .public)") })
    self.host = host
    Task {
      await host.register(TrackpadModule(holdsBackScrolling: settings.mayHoldBackScrolling))
      await host.register(MouseModule(), isOn: false)
    }

    permission.changed = { [weak self] in self?.update() }
    permission.check()
    update()

    // The trackpads may be others after the Mac slept.
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
    ) { _ in Task { await host.restartModules() } }
  }

  /// First nothing new comes in, then what was begun ends.
  func applicationWillTerminate(_: Notification) {
    host?.shutDown()
    actions.finish()
  }

  /// Without the permission macOS drops every key, so nothing runs.
  private func update() {
    let isEnabled = isEnabled && permission.isGranted
    if let host { Task { await host.setEnabled(isEnabled) } }
    show(status)
  }

  private func show(_ status: HostStatus) {
    self.status = status
    menu?.show(
      MenuContent(
        isEnabled: isEnabled, hasPermission: permission.isGranted, modules: status.modules,
        scrollProblem: status.scrollProblem))
  }

  private func obey(_ command: MenuCommand) {
    switch command {
    case .setEnabled(let enabled):
      isEnabled = enabled
      update()
    case .setModule(let id, let isOn):
      if let host { Task { await host.setModule(id, isOn: isOn) } }
    case .openPrivacySettings:
      permission.openSettings()
    case .quit:
      NSApplication.shared.terminate(nil)
    }
  }
}
