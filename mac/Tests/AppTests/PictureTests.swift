import Actions
import AppKit
import SettingsStorage
import SwiftUI
import Testing

import struct Host.HostStatus
import struct Host.ModuleProblem

@testable import InputManager

/// Draws every page and every state of the panel, without a screen. To look at
/// them: PICTURES_FOLDER=FOLDER swift test --filter PictureTests
@MainActor @Suite(.serialized) struct PictureTests {
  private static let folder = ProcessInfo.processInfo.environment["PICTURES_FOLDER"]

  nonisolated private static let trackpad = HostStatus.Module(
    id: "trackpad", title: "Trackpad gestures", isOn: true, changesScrolling: true)
  nonisolated private static let mouse = HostStatus.Module(
    id: "mouse", title: "Reverse the mouse wheel", isOn: false)
  private static func trackpad(problem: String) -> HostStatus.Module {
    var module = trackpad
    module.problem = ModuleProblem(problem)
    return module
  }

  private static let panels: [(String, PanelContent)] = {
    func panel(
      _ module: HostStatus.Module = trackpad, isEnabled: Bool = true, hasPermission: Bool = true,
      search: SearchProblem? = nil, scrolling: String? = nil, news: StartNews? = nil,
      trouble: SettingsKeeper.Trouble? = nil
    ) -> PanelContent {
      PanelContent(
        isEnabled: isEnabled, hasPermission: hasPermission, searchProblem: search,
        modules: [module, mouse], scrollProblem: scrolling.map { ModuleProblem($0) },
        startNews: news, trouble: trouble)
    }
    return [
      ("running", panel()), ("off", panel(isEnabled: false)),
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
      ("not-saved", panel(trouble: .cannotSave("No space left on device"))),
    ]
  }()

  @Test(arguments: [ColorScheme.light, .dark])
  func thePanelInEveryState(look: ColorScheme) throws {
    try draw(
      Image(nsImage: MenuIcon.image).resizable(), as: "menu-icon", look,
      size: NSSize(width: 144, height: 144))
    for (name, content) in Self.panels {
      try draw(PanelSheet(content: content, obey: { _ in }), as: "panel-\(name)", look)
    }
  }

  @Test(arguments: [ColorScheme.light, .dark])
  func everyPageOfTheWindow(look: ColorScheme) async throws {
    let bench = ModelBench(login: .on)
    await bench.model.start()
    bench.settle()
    bench.model.change {
      $0.file[section: "trackpad"] = Self.someTaps(in: $0.file[section: "trackpad"])
    }
    bench.settle()
    // The state of the modules comes from the Host a moment later.
    var states: [String] { bench.model.panel.modules.map(\.state) }
    for _ in 1...500 where states != ["Running", "Off"] {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(states == ["Running", "Off"])
    let file = URL(
      filePath: "/Users/somebody/Library/Application Support/input-manager/settings.json")
    for (page, height) in [("trackpad", 1340.0), ("mouse", 230), ("app", 440)] {
      try draw(
        SettingsPage(model: bench.model, page: page, file: file, showFile: {}),
        as: "page-\(page)", look, size: NSSize(width: 590, height: height))
      try draw(
        SettingsView(model: bench.model, file: file, page: page, showFile: {}),
        as: "window-\(page)", look, size: NSSize(width: 760, height: 620))
    }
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

  /// Without `size`, the view takes as much room as it needs.
  private func draw(
    _ view: some View, as name: String, _ look: ColorScheme, size: NSSize? = nil
  ) throws {
    let content = NSHostingView(rootView: view)
    let size = size ?? content.fittingSize
    #expect(size.width > 100 && size.height > 100)
    // The window is never on the screen. Some controls draw only inside one.
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered,
      defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: look == .dark ? .darkAqua : .aqua)
    window.contentView = content
    content.frame = NSRect(origin: .zero, size: size)
    content.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: .now + 0.05)
    let picture = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
    window.effectiveAppearance.performAsCurrentDrawingAppearance {
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
      NSColor.windowBackgroundColor.setFill()
      content.bounds.fill()
      NSGraphicsContext.restoreGraphicsState()
      content.cacheDisplay(in: content.bounds, to: picture)
    }
    window.close()
    guard let folder = Self.folder else { return }
    let data = try #require(picture.representation(using: .png, properties: [:]))
    try data.write(
      to: URL(filePath: folder).appending(path: "\(name)-\(look == .dark ? "dark" : "light").png"))
  }
}
