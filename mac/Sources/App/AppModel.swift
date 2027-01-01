import Actions
import Foundation
import InputCore
import ModuleKit
import Observation
import SettingsStorage
import os

import class Host.Host
import protocol Host.HostClock
import struct Host.HostSettings
import struct Host.HostStatus
import protocol Host.ScrollGating
import struct Host.SystemClock

/// What the panel and the window show and change. It hands every change on to
/// the settings file and to the Host.
@MainActor @Observable
final class AppModel {
  let entries: [any ModuleEntry]
  private var keeper: SettingsKeeper
  private var startNews: StartNews?
  private var status = HostStatus(isEnabled: false, modules: [])
  private var searchTrouble = SearchTrouble()
  private var hasPermission = false
  private(set) var loginState: LoginState
  /// Why macOS refused to change it.
  private(set) var loginProblem: String?
  /// It runs in a moment.
  private(set) var actionOnTrial: Action?

  /// Has to show this text to the user at once.
  @ObservationIgnored var tell: (String) -> Void = { _ in }
  /// Does what only the outside can: windows, other apps, the end.
  @ObservationIgnored var obeyOutside: (PanelCommand) -> Void = { _ in }

  @ObservationIgnored private let permission: Permission
  @ObservationIgnored private let loginItem: any LoginItem
  @ObservationIgnored private let desktop: any Desktop
  @ObservationIgnored private let scrollGate: any ScrollGating
  @ObservationIgnored private let clock: any HostClock
  @ObservationIgnored private let log = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "input-manager", category: "app")
  @ObservationIgnored private(set) lazy var actions = makeActions()
  @ObservationIgnored private(set) lazy var host = makeHost()
  /// The Host knows all modules.
  @ObservationIgnored private var isReady = false

  init(
    entries: [any ModuleEntry], keeper: SettingsKeeper, startNews: StartNews?,
    permission: Permission, loginItem: any LoginItem, desktop: any Desktop,
    scrollGate: any ScrollGating, clock: any HostClock = SystemClock()
  ) {
    self.entries = entries
    self.keeper = keeper
    self.startNews = startNews
    self.permission = permission
    self.loginItem = loginItem
    self.desktop = desktop
    self.scrollGate = scrollGate
    self.clock = clock
    loginState = loginItem.state
  }

  func start() async {
    permission.changed = { [weak self] in self?.permissionChanged() }
    permission.check()
    registerAtLogin()
    for entry in entries { await host.register(entry.makeModule(), isOn: false) }
    isReady = true
    apply()
  }

  /// First nothing new begins, then what was begun ends.
  func shutDown() {
    actions.setOpen(false)
    host.shutDown()
    actions.finish()
  }

  private func makeActions() -> ActionQueue {
    let log = log
    return ActionQueue(
      desktop: desktop,
      searchEnded: { [weak self] problem in
        Task { @MainActor in self?.searchEnded(problem) }
      },
      // The names of actions only, never what was searched for.
      log: { log.info("\($0, privacy: .public)") })
  }

  private func makeHost() -> Host {
    let (actions, log) = (actions, log)
    return Host(
      clock: clock,
      makeCore: { try GestureCore(settings: GestureCore.defaultSettings) },
      runAction: { actions.run($0, for: $1, dueAtMs: $2) },
      dropActions: { actions.dropWaiting() },
      scrollGate: scrollGate,
      statusChanged: { [weak self] status in
        Task { @MainActor in self?.take(status) }
      },
      // The Host only names gestures, actions and modules.
      log: { log.info("\($0, privacy: .public)") })
  }
}

// MARK: - What is shown

extension AppModel {
  var panel: PanelContent {
    PanelContent(
      isEnabled: settings.isEnabled, hasPermission: hasPermission,
      searchProblem: searchTrouble.problem, modules: status.modules,
      scrollProblem: status.scrollProblem, startNews: startNews, trouble: keeper.trouble)
  }

  /// The window shows it too: a change there may not be saved.
  var fileNotice: PanelContent.Notice? { keeper.trouble.map(PanelContent.Notice.init) }

  /// The user should see the panel without asking for it.
  var hasStartNews: Bool { startNews != nil || keeper.trouble != nil }

  /// What the app knows only when it looks.
  func lookAgain() {
    permission.check()
    loginState = loginItem.state
  }

  func clipboardIsReadable() {
    if searchTrouble.problem == .clipboardNotAllowed { searchEnded(nil) }
  }

  private func take(_ status: HostStatus) {
    self.status = status
    // The reason may be that the permission is gone.
    if status.scrollProblem != nil { permission.check() }
  }

  private func searchEnded(_ problem: SearchProblem?) {
    let isNews = searchTrouble.searchEnded(problem)
    if isNews, let problem { tell(problem.explanation) }
  }

  private func permissionChanged() {
    hasPermission = permission.isGranted
    apply()
  }
}

// MARK: - What the user changes

extension AppModel {
  var settings: AppSettings { AppSettings(file: keeper.settings) }

  /// Counts at once and is saved at once.
  func change(_ edit: (inout AppSettings) -> Void) {
    var settings = settings
    edit(&settings)
    guard settings != self.settings else { return }
    keeper.change(to: settings.file)
    apply()
  }

  /// Every change takes this one way to the Host, in its order: what was begun
  /// ends first, so no action comes from it.
  private func apply() {
    let settings = settings
    // Without the permission macOS drops every key, so nothing runs.
    let isRunning = settings.isEnabled && hasPermission
    // At once, even if the Host is busy.
    actions.setOpen(isRunning)
    guard isReady else { return }

    var choices = GestureChoices()
    for entry in entries { entry.add(settings.file[section: entry.id], to: &choices) }
    var forActions = ActionSettings()
    forActions.customShortcuts = choices.shortcuts
    forActions.opensLinksInBackground = settings.opensLinksInBackground
    let (actions, forCore) = (actions, forActions.forCore(choices.core))
    host.change(
      to: HostSettings(
        isEnabled: isRunning,
        modulesOn: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, settings.isOn($0)) }),
        sections: Dictionary(
          uniqueKeysWithValues: entries.map { ($0.id, settings.file[section: $0.id]) }),
        makeCore: { try GestureCore(settings: forCore) },
        changeActions: { [forActions] in actions.change(to: forActions) }))
  }

  func obey(_ command: PanelCommand) {
    switch command {
    case .setEnabled(let isOn): change { $0.isEnabled = isOn }
    case .setModule(let id, let isOn): change { $0.setModule(id, isOn: isOn) }
    case .tryModuleAgain(let id): Task { await host.setModule(id, isOn: true) }
    case .tryScrollingAgain: Task { await host.openScrollGateAgain() }
    case .saveAnyway: keeper.saveAnyway()
    case .hideStartNews: startNews = nil
    case .openPrivacySettings: permission.openSettings()
    case .allowClipboard, .showSettingsFile, .openSettings, .quit: obeyOutside(command)
    }
  }

  /// Opens all devices anew, those too that had given up.
  func restartTouchDetection() {
    let givenUp = status.modules.filter { $0.isOn && $0.problem != nil }.map(\.id)
    Task {
      for id in givenUp { await host.setModule(id, isOn: true) }
      await host.restartModules()
    }
  }

  /// Leaves the user time to go to the app that should get it.
  func tryAction(_ action: Action, afterS: Double = 2) {
    guard actionOnTrial == nil else { return }
    actionOnTrial = action
    Task {
      try? await Task.sleep(for: .seconds(afterS))
      actionOnTrial = nil
      actions.run(action, for: .tap(fingers: 3, count: 1), dueAtMs: desktop.nowMs)
    }
  }
}

// MARK: - Opening at login

extension AppModel {
  func setOpensAtLogin(_ isOn: Bool) {
    change { $0.opensAtLogin = isOn }
    turnLogin(on: isOn)
  }

  /// As in MacGesture, it is on until the user decides. What the user switched
  /// off in System Settings stays off. If the file could not be used, nobody
  /// knows what the user decided, so macOS is asked instead.
  private func registerAtLogin() {
    guard keeper.knowsTheUser else {
      if loginState != .notHere { change { $0.opensAtLogin = loginState == .on } }
      return
    }
    if settings.opensAtLogin, loginState == .off { turnLogin(on: true) }
  }

  private func turnLogin(on isOn: Bool) {
    do {
      try loginItem.turn(on: isOn)
      loginProblem = nil
    } catch {
      loginProblem = error.localizedDescription
      log.error("login item: \(error.localizedDescription, privacy: .public)")
    }
    loginState = loginItem.state
  }
}
