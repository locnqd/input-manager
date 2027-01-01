import Actions
import Foundation
import InputCore
import ModuleKit
import Observation
import SettingsStorage

import class Host.Host
import protocol Host.HostClock
import struct Host.HostSettings
import struct Host.HostStatus
import protocol Host.Recognizer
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
  private(set) var hasPermission = false
  private(set) var loginState: LoginState
  /// Why macOS refused to change it.
  private(set) var loginProblem: String?
  /// macOS said that the Mac goes to sleep, and nothing since. All is closed.
  private(set) var isAsleep = false
  /// It runs in a moment.
  private(set) var actionOnTrial: Action?
  @ObservationIgnored private var trial: Task<Void, Never>?

  /// Has to show this text to the user at once.
  @ObservationIgnored var tell: (String) -> Void = { _ in }
  /// Does what only the outside can: windows, other apps, the end.
  @ObservationIgnored var obeyOutside: (PanelCommand) -> Void = { _ in }

  @ObservationIgnored private let permission: Permission
  @ObservationIgnored private let loginItem: any LoginItem
  @ObservationIgnored private let desktop: any Desktop
  @ObservationIgnored private let scrollGate: any ScrollGating
  @ObservationIgnored private let clock: any HostClock
  @ObservationIgnored private let makeCore: MakeCore
  @ObservationIgnored private let log: @Sendable (String) -> Void
  @ObservationIgnored private var fileWatch: FileWatch?
  @ObservationIgnored private lazy var defaults = AppSettings(defaultsOf: entries).file
  @ObservationIgnored private(set) lazy var actions = makeActions()
  @ObservationIgnored private(set) lazy var host = makeHost()
  /// The Host knows all modules.
  @ObservationIgnored private var isReady = false

  typealias MakeCore = @Sendable (Settings) throws -> any Recognizer

  /// `log` must never get what the user selected, copied or opened.
  init(
    entries: [any ModuleEntry], keeper: SettingsKeeper, startNews: StartNews?,
    permission: Permission, loginItem: any LoginItem, desktop: any Desktop,
    scrollGate: any ScrollGating, clock: any HostClock = SystemClock(),
    makeCore: @escaping MakeCore = { try GestureCore(settings: $0) },
    log: @escaping @Sendable (String) -> Void = writeToLog
  ) {
    self.makeCore = makeCore
    self.log = log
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
    log("Input Manager \(Bundle.main.version) starts")
    if let fileState { log("settings file: \(fileState)") }
    permission.changed = { [weak self] in self?.permissionChanged() }
    permission.check()
    registerAtLogin()
    for entry in entries { await host.register(entry.makeModule(), isOn: false) }
    isReady = true
    apply()
    fileWatch = FileWatch(keeper.file) { [weak self] in
      Task { @MainActor in self?.lookAtFile() }
    }
  }

  /// First nothing new begins, then what was begun ends.
  func shutDown() {
    log("Input Manager ends")
    actions.setOpen(false)
    host.shutDown()
    actions.finish()
  }

  private func makeActions() -> ActionQueue {
    ActionQueue(
      desktop: desktop,
      searchEnded: { [weak self] problem in
        Task { @MainActor in self?.searchEnded(problem) }
      },
      // The names of actions only, never what was searched for.
      log: log)
  }

  private func makeHost() -> Host {
    let (actions, makeCore) = (actions, makeCore)
    return Host(
      clock: clock,
      makeCore: { try makeCore(GestureCore.defaultSettings) },
      runAction: { actions.run($0, for: $1, dueAtMs: $2) },
      dropActions: { actions.dropWaiting() },
      scrollGate: scrollGate,
      statusChanged: { [weak self] status in
        Task { @MainActor in self?.take(status) }
      },
      // The Host only names gestures, actions and modules.
      log: log)
  }
}

// MARK: - What is shown

extension AppModel {
  var panel: PanelContent {
    PanelContent(
      isEnabled: settings.isEnabled, hasPermission: hasPermission, isAsleep: isAsleep,
      searchProblem: searchTrouble.problem, modules: status.modules,
      scrollProblem: status.scrollProblem, startNews: startNews, fileNotice: fileNotice,
      symbols: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0.symbol) }))
  }

  /// The window shows it too: a change there may not be saved.
  var fileNotice: PanelContent.Notice? {
    if let trouble = keeper.trouble { return PanelContent.Notice(trouble) }
    let unusable = unusable(in: keeper.settings)
    return unusable.isEmpty ? nil : PanelContent.Notice(unusable: unusable)
  }

  private func unusable(in file: SettingsSection) -> [String] {
    AppSettings.unusable(in: file, for: entries, defaults: defaults)
  }

  /// The user should see the panel without asking for it.
  var hasStartNews: Bool { startNews != nil || fileNotice != nil }

  /// The user opened the panel or the window. This is what the app knows only
  /// when it looks.
  func lookAgain() {
    userIsHere()
    permission.check()
    loginState = loginItem.state
    lookAtFile()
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
    log(hasPermission ? "the permission is there" : "the permission is missing")
    apply()
  }
}

// MARK: - What the user changes

extension AppModel {
  var settings: AppSettings { AppSettings(file: keeper.settings) }

  /// Counts at once and is saved at once.
  func change(_ edit: (inout AppSettings) -> Void) {
    userIsHere()
    // First what stands in the file by now.
    lookAtFile()
    let before = (settings, fileState)
    keeper.change(unusable: unusable) {
      var settings = AppSettings(file: $0)
      edit(&settings)
      $0 = settings.file
    }
    logFileState(before: before.1)
    if settings != before.0 { apply() }
  }

  /// Somebody may have changed the settings file by hand.
  private func lookAtFile() {
    let before = (settings, fileState, loginChoice)
    let (oldNotice, hadTrouble) = (fileNotice, keeper.trouble != nil)
    keeper.look()
    fileWatch?.lookWhere()
    logFileState(before: before.1)
    // It may be half edited, so the user is not told twice.
    if !hadTrouble, let fileNotice, fileNotice != oldNotice { tell(fileNotice.text) }
    guard settings != before.0 else { return }
    log("settings file: somebody changed it, so its settings count now")
    if let loginChoice, loginChoice != before.2 { turnLogin(on: loginChoice) }
    apply()
  }

  /// For the log: what is not in order, if anything. Only the names of entries,
  /// never what stands there.
  private var fileState: String? {
    if let trouble = keeper.trouble { return trouble.forLog }
    let unusable = unusable(in: keeper.settings)
    return unusable.isEmpty ? nil : "cannot use \(unusable.joined(separator: ", "))"
  }

  private func logFileState(before: String?) {
    guard fileState != before else { return }
    log("settings file: \(fileState ?? "in order again")")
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
    let (actions, makeCore) = (actions, makeCore)
    let forCore = forActions.forCore(choices.core)
    host.change(
      to: HostSettings(
        isEnabled: isRunning,
        modulesOn: Dictionary(uniqueKeysWithValues: entries.map { ($0.id, settings.isOn($0)) }),
        sections: Dictionary(
          uniqueKeysWithValues: entries.map { ($0.id, settings.file[section: $0.id]) }),
        makeCore: { try makeCore(forCore) },
        changeActions: { [forActions] in actions.change(to: forActions) }))
  }

  func obey(_ command: PanelCommand) {
    userIsHere()
    switch command {
    case .setEnabled(let isOn): change { $0.isEnabled = isOn }
    case .setModule(let id, let isOn):
      guard let entry = entries.first(where: { $0.id == id }) else { return }
      change { $0.setModule(entry, isOn: isOn) }
    case .tryModuleAgain(let id): Task { await host.setModule(id, isOn: true) }
    case .tryScrollingAgain: Task { await host.openScrollGateAgain() }
    case .saveAnyway:
      // Maybe somebody put it in order meanwhile.
      lookAtFile()
      let before = fileState
      if keeper.trouble != nil { keeper.saveAnyway() }
      logFileState(before: before)
    case .hideStartNews: startNews = nil
    case .openPrivacySettings: permission.openSettings()
    case .allowClipboard, .showSettingsFile, .openSettings, .openPage, .quit:
      obeyOutside(command)
    }
  }

  /// Opens all devices anew, those too that had given up.
  func restartTouchDetection() {
    let givenUp = status.modules.filter { $0.isOn && $0.problem != nil }.map(\.id)
    Task {
      for id in givenUp { await host.setModule(id, isOn: true) }
      openAllAnew()
    }
  }

  /// Leaves the user time to go to the app that should get it.
  func tryAction(_ action: Action, afterS: Double = 2) {
    guard actionOnTrial == nil else { return }
    actionOnTrial = action
    trial = Task {
      try? await Task.sleep(for: .seconds(afterS))
      actionOnTrial = nil
      guard !Task.isCancelled else { return }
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
    if loginChoice == true, loginState == .off { turnLogin(on: true) }
  }

  /// Nothing if the file says something that is neither yes nor no. What macOS
  /// has stays then.
  private var loginChoice: Bool? {
    unusable(in: keeper.settings).contains { $0 == "app" || $0 == "app.opens_at_login" }
      ? nil : settings.opensAtLogin
  }

  private func turnLogin(on isOn: Bool) {
    do {
      try loginItem.turn(on: isOn)
      loginProblem = nil
    } catch {
      loginProblem = error.localizedDescription
      log("login item: \(error.localizedDescription)")
    }
    loginState = loginItem.state
  }
}

// MARK: - Sleep and other users

extension AppModel {
  func macFallsAsleep() {
    log("the Mac goes to sleep")
    dropWaiting()
    isAsleep = true
    host.fallAsleep()
  }

  /// The trackpads may be others now.
  func macWokeUp() {
    log("the Mac woke up")
    openAllAnew()
  }

  /// macOS may forget to tell of waking up. Whoever clicks proves it.
  private func userIsHere() {
    guard isAsleep else { return }
    log("the Mac is awake, but macOS did not tell")
    openAllAnew()
  }

  private func openAllAnew() {
    isAsleep = false
    host.restartModules()
  }

  func setAway(_ isAway: Bool) {
    dropWaiting()
    host.setAway(isAway)
  }

  /// Nobody knows which window is in front when the user comes back.
  private func dropWaiting() {
    trial?.cancel()
    actions.dropWaiting()
  }
}
