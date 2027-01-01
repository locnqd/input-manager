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
  private let log = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "input-manager", category: "app")
  private lazy var actions = makeActions()
  private var host: Host?
  private var menu: StatusMenu?

  private var isEnabled = true
  private var status = HostStatus(isEnabled: false, modules: [])
  private var searchTrouble = SearchTrouble()
  private let alertness = Alertness()

  func applicationDidFinishLaunching(_: Notification) {
    let menu = StatusMenu { [weak self] in self?.obey($0) }
    menu.willOpen = { [weak self] in self?.menuOpens() }
    self.menu = menu

    let actions = actions
    let settings = actionSettings.forCore(GestureCore.defaultSettings)
    let log = log
    let host = Host(
      makeCore: { try GestureCore(settings: settings) },
      runAction: { actions.run($0, for: $1, dueAtMs: $2) },
      dropActions: { actions.dropWaiting() },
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

    let notifications = NSWorkspace.shared.notificationCenter
    notifications.addObserver(
      forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
    ) { _ in
      actions.dropWaiting()
      host.forgetEverything()
    }
    // The trackpads may be others now.
    notifications.addObserver(
      forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
    ) { _ in Task { await host.restartModules() } }
  }

  private func makeActions() -> ActionQueue {
    let log = log
    return ActionQueue(
      desktop: MacDesktop(), settings: actionSettings,
      searchEnded: { [weak self] problem in
        Task { @MainActor in self?.searchEnded(problem) }
      },
      // The names of actions only, never what was searched for.
      log: { log.info("\($0, privacy: .public)") })
  }

  /// First nothing new begins, then what was begun ends.
  func applicationWillTerminate(_: Notification) {
    actions.setOpen(false)
    host?.shutDown()
    actions.finish()
  }

  /// Without the permission macOS drops every key, so nothing runs.
  private func update() {
    let isEnabled = isEnabled && permission.isGranted
    // At once, even if the Host is busy.
    actions.setOpen(isEnabled)
    if let host { Task { await host.setEnabled(isEnabled) } }
    show(status)
  }

  private func show(_ status: HostStatus) {
    self.status = status
    // The reason may be that the permission is gone.
    if status.scrollProblem != nil { permission.check() }
    let content = MenuContent(
      isEnabled: isEnabled, hasPermission: permission.isGranted,
      searchProblem: searchTrouble.problem, modules: status.modules,
      scrollProblem: status.scrollProblem)
    menu?.show(content)
    alertness.isNeeded = content.isActive
  }

  private func menuOpens() {
    permission.check()
    if searchTrouble.problem == .clipboardNotAllowed, MacClipboard().isReadable {
      searchEnded(nil)
    }
  }

  private func searchEnded(_ problem: SearchProblem?) {
    let isNews = searchTrouble.searchEnded(problem)
    show(status)
    if isNews, let problem { menu?.tell(problem.explanation) }
  }

  /// macOS lists the app under the clipboard settings only after it has asked.
  private func allowClipboard() {
    Task {
      await Task.detached { MacClipboard().letMacOSAsk() }.value
      if !MacClipboard().isReadable { permission.showPrivacySettings() }
    }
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
    case .allowClipboard:
      allowClipboard()
    case .quit:
      NSApplication.shared.terminate(nil)
    }
  }
}
