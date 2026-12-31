import Actions
import AppKit
import OldApp
import ScrollGate
import SettingsStorage

/// Puts the parts together, and takes them down when the app quits.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private let permission = Permission()
  private let alertness = Alertness()
  private let file: SettingsFile
  private let model: AppModel
  private var icon: StatusIcon?
  private lazy var window = SettingsWindow(model: model, file: file.url) { [weak self] in
    self?.obey(.showSettingsFile)
  }

  init(_ options: LaunchOptions) {
    file = SettingsFile(folder: options.settingsFolder)
    let start = Start(file: file, oldSettings: { options.isTrial ? nil : .ofThisUser() })
    model = AppModel(
      entries: allModules, keeper: start.keeper, startNews: start.news, permission: permission,
      loginItem: MacLoginItem(isTrial: options.isTrial), desktop: MacDesktop(),
      scrollGate: ScrollGate())
  }

  func applicationDidFinishLaunching(_: Notification) {
    NSApplication.shared.mainMenu = .ofThisApp(settings: #selector(openSettings), of: self)
    let icon = StatusIcon(model: model)
    icon.willOpen = { [weak self] in self?.panelOpens() }
    self.icon = icon
    model.tell = { [weak icon] in icon?.tell($0) }
    model.obeyOutside = { [weak self] in self?.obey($0) }

    let model = model
    Task { await model.start() }
    Task { [alertness] in
      for await isActive in Observations({ model.panel.isActive }) {
        icon.isActive = isActive
        alertness.isNeeded = isActive
      }
    }
    if model.hasStartNews { icon.openPanel() }
    watchSleep()
  }

  private func watchSleep() {
    let (host, actions) = (model.host, model.actions)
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

  func applicationWillTerminate(_: Notification) { model.shutDown() }

  private func panelOpens() {
    model.lookAgain()
    if MacClipboard().isReadable { model.clipboardIsReadable() }
  }

  @objc private func openSettings() { obey(.openSettings) }

  private func obey(_ command: PanelCommand) {
    switch command {
    case .openSettings:
      icon?.closePanel()
      window.open()
    case .showSettingsFile:
      NSWorkspace.shared.activateFileViewerSelecting([file.url])
    case .allowClipboard:
      allowClipboard()
    case .quit:
      NSApplication.shared.terminate(nil)
    default: break
    }
  }

  /// macOS lists the app under the clipboard settings only after it has asked.
  private func allowClipboard() {
    Task {
      await Task.detached { MacClipboard().letMacOSAsk() }.value
      if !MacClipboard().isReadable { permission.showPrivacySettings() }
    }
  }
}
