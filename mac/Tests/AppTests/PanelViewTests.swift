import AppKit
import Testing

@testable import InputManager

/// The panel as the keyboard and VoiceOver meet it.
@MainActor struct PanelViewTests {
  @Test func everyPartHasANameAndDoesWhatItSays() async throws {
    var modules = [Self.module("trackpad"), Self.module("mouse"), Self.module("keyboard")]
    modules[0].hasProblem = true
    modules[0].button = .init("Try Again", .tryModuleAgain("trackpad"))
    modules[2].hasProblem = true
    modules[2].button = .init("Open Settings…", .openPage("keyboard"))
    let panel = Panel(showing: modules, hasPermission: false)
    defer { panel.window.close() }

    let parts = try await panel.parts()
    #expect(
      parts.map(\.name).filter { !$0.isEmpty } == [
        "Input Manager enabled", "Warning", "Open Privacy & Security…", "Devices", "The trackpad",
        "Try Again: The trackpad", "The mouse", "The keyboard", "Open Settings…: The keyboard",
        "Settings…", "Quit Input Manager",
      ])
    #expect(
      parts.filter { $0.role == .checkBox }.map(\.name) == [
        "Input Manager enabled", "The trackpad", "The mouse", "The keyboard",
      ])
    #expect(
      parts.filter { $0.role == .checkBox }.compactMap(\.hint) == [
        "State of the trackpad", "State of the mouse", "State of the keyboard",
      ])

    for name in [
      "The mouse", "Try Again: The trackpad", "Open Settings…: The keyboard", "Settings…",
      "Quit Input Manager",
    ] {
      try #require(parts.first { $0.name == name }).press()
    }
    #expect(
      panel.obeyed == [
        .setModule("mouse", isOn: false), .tryModuleAgain("trackpad"), .openPage("keyboard"),
        .openSettings, .quit,
      ])
  }

  @Test func voiceOverReadsEveryState() async throws {
    let states = [
      "Running", "Off", "Off, because Input Manager is off", "Needs permission",
      "No trackpad found", "Paused while the Mac sleeps", "Running, but cannot change scrolling",
    ]
    let panel = Panel(
      showing: states.enumerated().map { number, state in
        var module = Self.module("\(number)")
        module.state = state
        module.hasProblem = state == "No trackpad found"
        return module
      })
    defer { panel.window.close() }
    let parts = try await panel.parts()
    #expect(parts.compactMap(\.text).filter(states.contains) == states)
    #expect(parts.filter { $0.role == .checkBox }.compactMap(\.hint) == states)
  }

  @Test func theKeysOfTheMenuRowsWork() async throws {
    let panel = Panel(showing: [Self.module("mouse")])
    defer { panel.window.close() }
    _ = try await panel.parts()
    #expect(panel.press(","))
    #expect(panel.press("q"))
    #expect(panel.obeyed == [.openSettings, .quit])
  }

  @Test func withoutTheKeyboardThePanelHasNoKeys() async throws {
    let panel = Panel(showing: [Self.module("mouse")], hasKeys: false)
    defer { panel.window.close() }
    _ = try await panel.parts()
    #expect(!panel.press(","))
    #expect(!panel.press("q"))
    #expect(panel.obeyed.isEmpty)
  }

  @Test func theMenuIconIsATemplateOfTheRightSize() {
    #expect(MenuIcon.image.isTemplate)
    #expect(MenuIcon.image.size == NSSize(width: 19, height: 18))
  }

  private static func module(_ id: String) -> PanelContent.Module {
    PanelContent.Module(
      id: id, title: "The \(id)", symbol: "gearshape", isOn: true, state: "State of the \(id)")
  }
}

@MainActor private final class Panel {
  private(set) var obeyed: [PanelCommand] = []
  private(set) var window: PictureWindow!

  init(showing modules: [PanelContent.Module], hasPermission: Bool = true, hasKeys: Bool = true) {
    var content = PanelContent(isEnabled: true, hasPermission: hasPermission, modules: [])
    content.modules = modules
    window = PictureWindow(
      showing: PanelSheet(
        content: content, hasKeys: hasKeys, obey: { [unowned self] in obeyed.append($0) }),
      size: nil, .light, in: .panel)
  }

  func press(_ key: String) -> Bool {
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
      windowNumber: window.windowNumber, context: nil, characters: key,
      charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0
    ).map(window.performKeyEquivalent) ?? false
  }

  /// What VoiceOver finds, in its order.
  func parts() async throws -> [Part] {
    // SwiftUI makes the parts only once somebody seems to listen.
    NSApplication.shared.perform(
      NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true,
      with: "AXEnhancedUserInterface"
    )
    _ = NSApplication.shared.setActivationPolicy(.prohibited)
    window.orderBack(nil)
    let content = try #require(window.contentView)
    for _ in 1...200 {
      let children = Part(object: content).children
      if children.contains(where: { $0.name == "Quit Input Manager" }) { return children }
      try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record("The panel shows no parts to VoiceOver")
    return []
  }
}

/// SwiftUI's parts answer to the names of the protocol, but do not declare it.
@MainActor private struct Part {
  let object: NSObject

  var role: NSAccessibility.Role? { ask("accessibilityRole").map(NSAccessibility.Role.init) }
  var name: String { ask("accessibilityLabel") ?? "" }
  var text: String? { role == .staticText ? ask("accessibilityValue") : nil }
  var hint: String? { ask("accessibilityHelp") }
  var children: [Part] {
    (ask("accessibilityChildren") as [NSObject]?)?.map(Part.init) ?? []
  }

  /// As VoiceOver does it.
  func press() { object.perform(#selector(NSAccessibilityProtocol.accessibilityPerformPress)) }

  private func ask<Answer>(_ question: String) -> Answer? {
    let question = Selector(question)
    guard object.responds(to: question) else { return nil }
    return object.perform(question)?.takeUnretainedValue() as? Answer
  }
}
