import Actions
import AppKit
import SettingsStorage
import SwiftUI
import Testing

import struct Host.HostStatus
import struct Host.ModuleProblem

@testable import InputManager

/// Draws every page and every state of the panel, in windows beside the screen.
/// To look at them: PICTURES_FOLDER=FOLDER scripts/test-mac.sh --filter PictureTests
@MainActor @Suite(.serialized) struct PictureTests {
  private static let folder = ProcessInfo.processInfo.environment["PICTURES_FOLDER"]

  nonisolated private static let trackpad = HostStatus.Module(
    id: "trackpad", title: "Trackpad gestures", isOn: true, changesScrolling: true)
  nonisolated private static let mouse = HostStatus.Module(
    id: "mouse", title: "Reverse the mouse wheel", isOn: false)
  nonisolated private static let keyboard = HostStatus.Module(
    id: "keyboard", title: "Changed keys", isOn: false)
  private static let symbols = Dictionary(
    uniqueKeysWithValues: allModules(settingsFolder: URL(filePath: "/nowhere"), log: { _ in })
      .map { ($0.id, $0.symbol) })
  private static func trackpad(problem: String) -> HostStatus.Module {
    var module = trackpad
    module.problem = ModuleProblem(problem)
    return module
  }

  private static let panels: [(String, PanelContent)] = {
    let symbols = Self.symbols
    func panel(
      _ module: HostStatus.Module = trackpad, isEnabled: Bool = true, hasPermission: Bool = true,
      isAsleep: Bool = false, search: SearchProblem? = nil, scrolling: String? = nil,
      news: StartNews? = nil,
      trouble: SettingsKeeper.Trouble? = nil,
      fileNotice: PanelContent.Notice? = nil
    ) -> PanelContent {
      PanelContent(
        isEnabled: isEnabled, hasPermission: hasPermission, isAsleep: isAsleep,
        searchProblem: search,
        modules: [module, mouse, keyboard], scrollProblem: scrolling.map { ModuleProblem($0) },
        startNews: news, fileNotice: trouble.map(PanelContent.Notice.init) ?? fileNotice,
        symbols: symbols)
    }
    return [
      ("running", panel()), ("off", panel(isEnabled: false)),
      ("asleep", panel(isAsleep: true)),
      ("no-permission", panel(hasPermission: false)),
      ("no-trackpad", panel(trackpad(problem: "No trackpad found"))),
      ("after-faults", panel(trackpad(problem: "Stopped after repeated faults"))),
      (
        "scrolling-left-alone",
        panel(scrolling: "macOS no longer lets Input Manager change scrolling")
      ),
      ("clipboard-not-allowed", panel(search: .clipboardNotAllowed)),
      ("clipboard-not-complete", panel(search: .clipboardNotComplete)),
      ("search-took-too-long", panel(search: .tookTooLong)),
      (
        "taken-over",
        panel(
          hasPermission: false,
          news: .tookOver(found: ["actions for taps", "how links open"], wasEnabled: true))
      ),
      (
        "taken-over-while-off",
        panel(isEnabled: false, news: .tookOver(found: ["actions for taps"], wasEnabled: false))
      ),
      (
        "broken-file",
        panel(news: .keptBrokenFile(name: "settings 2027-01-31 18.05.09.json"))
      ),
      ("newer-file", panel(trouble: .newerFile)),
      ("unreadable-file", panel(trouble: .cannotRead("Permission denied"))),
      (
        "unusable-entries",
        panel(
          fileNotice: PanelContent.Notice(unusable: [
            "app.enabled", "trackpad.four_finger_taps.once", "trackpad.taps.window_ms",
          ]))
      ),
      ("not-saved", panel(trouble: .cannotSave("No space left on device"))),
    ]
  }()

  @Test(arguments: [ColorScheme.light, .dark])
  func thePanelInEveryState(look: ColorScheme) async throws {
    try await draw(
      Image(nsImage: MenuIcon.image).resizable(), as: "menu-icon", look,
      size: NSSize(width: 152, height: 144))
    for (name, content) in Self.panels {
      try await draw(
        PanelSheet(content: content, hasKeys: true, obey: { _ in }),
        as: "panel-\(name)", look, in: .panel)
    }
  }

  @Test(arguments: [ColorScheme.light, .dark])
  func everyPageOfTheWindow(look: ColorScheme) async throws {
    let bench = ModelBench(login: .on)
    bench.keyboards.plugIn(.init("Apple Internal Keyboard", isBuiltIn: true))
    bench.keyboards.plugIn(.init("PC Keyboard", vendor: 0x1111, product: 0x22))
    await bench.model.start()
    bench.settle()
    // The state of the modules comes from the Host a moment later.
    var states: [String] { bench.model.panel.modules.map(\.state) }
    for _ in 1...500 where states != ["Running", "Off", "Off"] {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(states == ["Running", "Off", "Off"])
    let file = URL(
      filePath: "/Users/somebody/Library/Application Support/input-manager/settings.json")
    func window(_ page: String) -> SettingsView {
      SettingsView(model: bench.model, file: file, place: SettingsPlace(page: page), showFile: {})
    }
    for page in ["trackpad", "mouse", "keyboard", "app"] {
      try await draw(
        window(page), as: "window-\(page)", look, size: SettingsWindow.size, in: .window)
    }
    bench.model.change {
      $0.file[section: "trackpad"] = Self.someTaps(in: $0.file[section: "trackpad"])
    }
    bench.settle()
    for (page, height) in [("trackpad", 1340.0), ("mouse", 230), ("app", 440)] {
      try await draw(
        SettingsPage(
          model: bench.model, file: file, place: SettingsPlace(page: page), showFile: {}),
        as: "page-\(page)", look, size: NSSize(width: 590, height: height))
    }
    bench.model.shutDown()
  }

  /// With made-up keyboards, and each answer to the question about Input
  /// Monitoring.
  @Test(arguments: [ColorScheme.light, .dark])
  func thePageOfTheKeyboards(look: ColorScheme) async throws {
    let bench = ModelBench(login: .on)
    bench.keyboards.plugIn(.init("Apple Internal Keyboard", isBuiltIn: true))
    bench.keyboards.plugIn(.init("PC Keyboard", vendor: 0x1111, product: 0x22))
    await bench.model.start()
    bench.model.obey(.setModule("keyboard", isOn: true))
    func change(_ keyboard: String, _ keys: [String: String]) {
      bench.model.change {
        for (from, to) in keys {
          $0.file[section: "keyboard"][section: "key_changes"][section: "keyboards"][
            section: keyboard][section: "keys"].set(from, to: to)
        }
      }
    }
    func draw(_ name: String, panelSays state: String, height: Double) async throws {
      bench.settle()
      for _ in 1...500 where bench.model.panel.modules.last?.state != state {
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(bench.model.panel.modules.last?.state == state)
      try await self.draw(
        SettingsPage(
          model: bench.model, file: bench.folder, place: SettingsPlace(page: "keyboard"),
          showFile: {}), as: "page-keyboard-\(name)", look,
        size: NSSize(width: 590, height: height))
      try await self.draw(
        PanelSheet(content: bench.model.panel, hasKeys: true, obey: { _ in }),
        as: "panel-keyboard-\(name)", look, in: .panel)
    }
    change("1111:0022", ["left_command": "left_option", "left_option": "left_command"])
    try await draw("windows-and-alt", panelSays: "Running", height: 520)
    change("1111:0022", ["q": "escape"])
    change("built_in", ["escape": "caps_lock"])
    let waits = "1 key needs Input Monitoring"
    try await draw("not-decided", panelSays: waits, height: 900)
    bench.keyboards.allow(.refused)
    bench.model.macWokeUp()
    try await draw("refused", panelSays: waits, height: 900)
    bench.keyboards.allow(.allowed)
    bench.model.macWokeUp()
    try await draw("allowed", panelSays: "Running", height: 760)
    bench.keyboards.refuseTables(true)
    change("1111:0022", ["f1": "f2"])
    try await draw(
      "macos-refuses", panelSays: "PC Keyboard: macOS refused the changes", height: 860)
    bench.model.shutDown()
  }

  /// One shortcut that is recorded and one that is not.
  private static func someTaps(in section: SettingsSection) -> SettingsSection {
    var section = section
    section[section: "five_finger_taps"].set("on", to: true)
    section[section: "five_finger_taps"][section: "once"].set("action", to: "custom_shortcut")
    section[section: "five_finger_taps"][section: "once"][section: "shortcut"].set(
      "key_code", to: 40)
    section[section: "five_finger_taps"][section: "once"][section: "shortcut"].set(
      "modifiers", to: ["command", "shift"])
    section[section: "five_finger_taps"][section: "twice"].set("action", to: "custom_shortcut")
    return section
  }

  /// Without `size`, the view takes as much room as it needs. It is drawn in any
  /// case, and kept as a picture only if there is a folder for it.
  private func draw(
    _ view: some View, as name: String, _ look: ColorScheme, size: NSSize? = nil,
    in frame: PictureWindow.Frame = .none
  ) async throws {
    let window = PictureWindow(showing: view, size: size, look, in: frame)
    defer { window.close() }
    let content = try #require(window.contentView)
    #expect(content.frame.width > 100 && content.frame.height > 100)
    content.layoutSubtreeIfNeeded()
    let drawing = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
    content.cacheDisplay(in: content.bounds, to: drawing)

    guard let folder = Self.folder else { return }
    let picture = try await #require(window.photograph())
    let data = try #require(picture.representation(using: .png, properties: [:]))
    let place = URL(filePath: folder)
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    try data.write(
      to: place.appending(path: "\(name)-\(look == .dark ? "dark" : "light").png"))
  }
}
