import Foundation
import ModuleKit
import OldApp
import SettingsStorage
import Testing

import class DeveloperKit.TestFolder

@testable import InputManager

/// What the app begins with, from made-up files and made-up old settings.
@MainActor struct StartTests {
  private let testFolder = TestFolder()
  private var folder: URL { testFolder.url }
  private var file: SettingsFile { SettingsFile(folder: folder) }
  private var defaults: AppSettings { AppSettings(defaultsOf: entries) }
  private var entries: [any ModuleEntry] { allModules(settingsFolder: folder, log: { _ in }) }

  private func put(_ text: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file.url)
  }

  @Test func withoutAnOldAppAllIsAsInVersion453() {
    let start = Start(file: file, entries: entries, oldSettings: { nil })
    let settings = AppSettings(file: start.keeper.settings)
    #expect(settings == defaults)
    #expect(settings.isEnabled && settings.opensAtLogin && !settings.opensLinksInBackground)
    #expect(entries.map(settings.isOn) == [true, false, false])
    #expect(start.news == nil)
    #expect(start.keeper.trouble == nil)
  }

  @Test func theOldSettingsAreTakenOverOnce() throws {
    let values: [String: Any] = [
      "isEnabled": false, "openLinksInBackground": true, "invertMouseScrolling": true,
      "multiTapWindow": 0.4,
    ]
    let start = Start(file: file, entries: entries, oldSettings: { OldSettings(values) })
    let settings = AppSettings(file: start.keeper.settings)
    #expect(!settings.isEnabled && settings.opensAtLogin && settings.opensLinksInBackground)
    #expect(entries.map(settings.isOn) == [true, true, false])
    #expect(settings.file[section: "trackpad"][section: "taps"].number("window_ms") == 400)
    let found = try #require(OldSettings(values)).found
    #expect(start.news == .tookOver(found: found, wasEnabled: false))

    let second = Start(
      file: file, entries: entries,
      oldSettings: {
        Issue.record("asked again")
        return nil
      })
    #expect(second.keeper.settings == start.keeper.settings.saved)
    #expect(second.news == nil)
  }

  @Test func aBrokenFileIsKeptAndNamed() throws {
    try put(#"{"app": {"enab"#)
    let start = Start(
      file: file, entries: entries,
      oldSettings: {
        Issue.record("this is not the first start")
        return nil
      })
    #expect(AppSettings(file: start.keeper.settings) == defaults)
    guard case .keptBrokenFile(let name) = start.news else {
      Issue.record("the user is not told")
      return
    }
    let kept = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
    #expect(kept == #"{"app": {"enab"#)
  }

  @Test func aNewerFileIsLeftAlone() throws {
    let newer = #"{"version": 2, "app": {"enabled": false}}"#
    try put(newer)
    let start = Start(file: file, entries: entries, oldSettings: { nil })
    #expect(start.keeper.trouble == .newerFile)
    #expect(try String(contentsOf: file.url, encoding: .utf8) == newer)
  }

  @Test func aTrialKeepsToItsFolder() throws {
    let trial = try LaunchOptions(["app", "--settings-folder", "/tmp/some where"])
    #expect(trial.isTrial)
    #expect(trial.settingsFolder.path == "/tmp/some where")
    #expect(!(try LaunchOptions(["app"])).isTrial)
    let failing = try LaunchOptions(["app", "--core-fails-after", "300"])
    #expect(failing.coreFailsAfterReports == 300 && !failing.isTrial)
    #expect(try LaunchOptions(["app"]).coreFailsAfterReports == nil)
    #expect(try LaunchOptions(["app"]).settingsFolder.path.hasSuffix("/input-manager"))
  }

  @Test(arguments: [
    ["--settings-folder"], ["--settings-folder", ""], ["--settings-folder", "--other"],
    ["--settings-folder=/tmp/x"],
  ])
  func aTrialWithoutAFolderIsRefused(arguments: [String]) {
    #expect(throws: LaunchOptions.Mistake.self) { try LaunchOptions(["app"] + arguments) }
  }

  /// It would use the real settings otherwise.
  @Test(arguments: [
    ["--setings-folder", "/tmp/x"], ["--settings-folders", "/tmp/x"],
    ["-settings-folder", "/tmp/x"],
    ["-settingsfolder", "/tmp/x"], ["-settings_folder", "/tmp/x"], ["-SettingsFolder", "/tmp/x"],
    ["-setingsfoldr", "/tmp/x"], ["-", "/tmp/x"], ["—settings-folder", "/tmp/x"], ["/tmp/x"],
    ["--settings-folder", "/tmp/x", "/tmp/y"], ["-NSSomething", "YES", "--setings-folder"],
  ])
  func whatIsMistypedIsRefused(arguments: [String]) {
    #expect(throws: LaunchOptions.Mistake.self) { try LaunchOptions(["app"] + arguments) }
  }

  @Test func whatMacOSPassesIsNoMistake() throws {
    let own = ["-psn_0_12345", "-AppleLanguages", "(en-US)", "-NSQuitAlwaysKeepsWindows", "NO"]
    #expect(try LaunchOptions(["app"] + own) == LaunchOptions(["app"]))
    for more in [
      ["-NSDocumentRevisionsDebugMode", "YES"], ["-AppleLocale", "en-US"], ["-NSSomething", "-1"],
      ["-com.apple.some-thing", "1"], ["-CGSomething", "YES"], ["-NSNewFolderSettings", "1"],
    ] {
      #expect(try LaunchOptions(["app"] + more) == LaunchOptions(["app"]))
    }
    let trial = try LaunchOptions(["app"] + own + ["--settings-folder", "/tmp/x"] + own)
    #expect(trial.isTrial && trial.settingsFolder.path == "/tmp/x")
  }

  /// Only asked, never changed.
  @Test func onlyAnInstalledAppOpensAtLogin() throws {
    let elsewhere = MacLoginItem(
      isTrial: false, app: URL(filePath: "/Users/somebody/Applications/Input Manager.app"))
    #expect(elsewhere.state == .notHere)
    try elsewhere.turn(on: true)
    let trial = MacLoginItem(isTrial: true, app: URL(filePath: "/Applications/Input Manager.app"))
    #expect(trial.state == .notHere)
    try trial.turn(on: true)
    #expect(elsewhere.state == .notHere && trial.state == .notHere)
  }
}

extension SettingsSection {
  /// As it comes back from the file.
  var saved: Self {
    var section = self
    section.set("version", to: Double(SettingsFile.version))
    return section
  }
}
