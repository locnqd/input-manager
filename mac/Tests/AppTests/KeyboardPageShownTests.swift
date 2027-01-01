import AppKit
import InputCore
import SwiftUI
import Testing

@testable import InputManager
@testable import KeyboardModule

/// The real page in the real settings view. Nobody sees the window, and it takes
/// no key.
@MainActor struct KeyboardPageShownTests {
  private let bench: ModelBench
  private let state: KeyboardPageState
  private let place = SettingsPlace(page: "keyboard")
  private let pc: UInt64
  private static let id = "1111:0022"

  init() async throws {
    bench = await ModelBench.running()
    state = try #require(bench.entry("keyboard") as? KeyboardEntry).state
    // Windows of other tests close meanwhile. Here only the page itself counts.
    state.center = NotificationCenter()
    pc = bench.keyboards.plugIn(.init("PC Keyboard", vendor: 0x1111, product: 0x22))
    bench.model.obey(.setModule("keyboard", isOn: true))
    bench.model.change {
      $0.file[section: "keyboard"][section: "key_changes"][section: "keyboards"][
        section: Self.id][section: "keys"].set("caps_lock", to: "escape")
    }
    bench.settle()
  }

  private func wait(_ comment: Comment, for isTrue: () -> Bool) async throws {
    for _ in 1...500 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(isTrue(), comment)
  }

  private func show() -> NSWindow {
    _ = NSApplication.shared.setActivationPolicy(.prohibited)
    let view = SettingsView(model: bench.model, file: bench.folder, place: place, showFile: {})
    let window = PictureWindow(showing: view, size: SettingsWindow.size, .light, in: .window)
    window.orderBack(nil)
    return window
  }

  private var saved: [String] {
    let section = bench.model.settings.file[section: "keyboard"]
    return (KeyboardSettings(section).keyboards[Self.id]?.changes ?? []).map {
      "\($0.from.name) \($0.to.name)"
    }
  }

  enum End: CaseIterable { case otherPage, closed }

  @Test(arguments: End.allCases) func leavingThePageEndsTheWait(end: End) async throws {
    // As in the app, which lets its window go when it closes.
    let settings = SettingsWindow(model: bench.model, file: bench.folder) {}
    settings.place.page = "keyboard"
    autoreleasepool { settings.bringBack().layoutIfNeeded() }
    try await wait("the page looks for keyboards") { !state.status.connected.isEmpty }
    let other = bench.keyboards.plugIn(.init("Other", vendor: 0x1111, product: 0x23))
    try await wait("and again") { state.status.connected.count == 2 }
    bench.keyboards.unplug(other)

    state.wait(for: .init(keyboard: Self.id, line: nil, side: .from)) { _, _ in }
    try await wait("paused") { state.isPaused }
    #expect(state.isListening && bench.keyboards.keyboard(pc)?.counts == [])
    switch end {
    case .otherPage: settings.place.page = "trackpad"
    case .closed: autoreleasepool { settings.bringBack().close() }
    }
    try await wait("ended") { state.field == nil && !state.isListening }
    try await wait("changed again") { bench.keyboards.keyboard(pc)?.counts.count == 1 }
    #expect(!state.isShown)
    autoreleasepool { settings.bringBack().close() }
    bench.model.shutDown()
  }

  /// With a click on the button that macOS shows.
  @Test(arguments: [true, false]) func theSameKeyTwiceAsks(replaces: Bool) async throws {
    let window = show()
    defer { window.close() }
    try await wait("the page is there") { !state.status.connected.isEmpty }
    let pc = try #require(state.status.connected.first { $0.id == Self.id })
    var section = bench.model.settings.file[section: "keyboard"]
    func key(_ name: String) throws -> Key { try #require(Key(named: name)) }
    state.addLine(for: pc)
    state.choose(
      try key("tab"), for: .init(keyboard: pc.id, line: nil, side: .to), of: pc, in: &section)
    state.choose(
      try key("caps_lock"), for: .init(keyboard: pc.id, line: nil, side: .from), of: pc,
      in: &section)
    try await wait("asks") { window.attachedSheet != nil }
    let sheet = try #require(window.attachedSheet?.contentView)
    let button = try #require(
      Self.buttons(in: sheet).first { $0.title == (replaces ? "Replace" : "Cancel") })
    button.performClick(nil)
    try await wait("answered") { state.question == nil }
    try await wait("done") { saved == [replaces ? "caps_lock tab" : "caps_lock escape"] }
    bench.model.shutDown()
  }

  private static func buttons(in view: NSView) -> [NSButton] {
    (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons(in:))
  }
}
