import AppKit
import Carbon.HIToolbox
import DeveloperKit
import Foundation
import InputCore
import SettingsStorage
import Testing

@testable import KeyboardModule

@MainActor struct KeyboardPageTests {
  private let system = MadeUpKeyboards()
  private let folder = TestFolder()
  private let center = NotificationCenter()
  private let tables: KeyTables
  private let state: KeyboardPageState
  private let office = KeyboardStatus.Keyboard(id: KeyBench.officeID, name: "Office")
  private typealias Field = KeyboardPageState.Field

  init() {
    tables = KeyTables(folder: folder.url, system: system, log: { _ in })
    state = KeyboardPageState(tables: tables)
    state.center = center
  }

  private func key(_ name: String) throws -> Key { try #require(Key(named: name)) }
  private func field(_ side: Field.Side, of line: Key? = nil) -> Field {
    Field(keyboard: office.id, line: line, side: side)
  }
  private func keys(_ section: SettingsSection) -> [String] {
    (KeyboardSettings(section).keyboards[office.id]?.changes ?? []).map {
      "\($0.from.name) \($0.to.name)"
    }
  }
  private func add(_ from: String, _ to: String, in section: inout SettingsSection) throws {
    state.addLine(for: office)
    state.choose(try key(from), for: field(.from), of: office, in: &section)
    state.choose(try key(to), for: field(.to), of: office, in: &section)
  }

  @Test func aLineCountsOnceItIsComplete() throws {
    var section = KeyboardSettings.defaults
    state.addLine(for: office)
    state.choose(try key("left_command"), for: field(.from), of: office, in: &section)
    #expect(keys(section).isEmpty && state.drafts[office.id]?.from?.name == "left_command")
    state.choose(try key("left_command"), for: field(.to), of: office, in: &section)
    #expect(state.changesNothing == office.id && keys(section).isEmpty)
    state.choose(try key("left_option"), for: field(.to), of: office, in: &section)
    #expect(keys(section) == ["left_command left_option"])
    #expect(state.drafts[office.id] == nil && state.changesNothing == nil)

    let line = try key("left_command")
    state.choose(try key("right_command"), for: field(.from, of: line), of: office, in: &section)
    #expect(keys(section) == ["right_command left_option"])
    state.removeLine(try key("right_command"), of: office, in: &section)
    #expect(section == KeyboardSettings.defaults, "nothing is left behind")
  }

  @Test func theSameKeyTwiceIsAskedAbout() throws {
    var section = KeyboardSettings.defaults
    try add("caps_lock", "escape", in: &section)
    try add("f1", "f2", in: &section)
    state.addLine(for: office)
    state.choose(try key("tab"), for: field(.to), of: office, in: &section)
    state.choose(try key("caps_lock"), for: field(.from), of: office, in: &section)
    #expect(state.question?.change.to.name == "escape")
    state.leaveAsItIs()
    #expect(state.question == nil && keys(section) == ["caps_lock escape", "f1 f2"])
    state.choose(try key("caps_lock"), for: field(.from), of: office, in: &section)
    state.replace(try #require(state.question), in: &section)
    #expect(keys(section) == ["caps_lock tab", "f1 f2"])

    // The same for a line that is there already.
    let line = try key("f1")
    state.choose(try key("caps_lock"), for: field(.from, of: line), of: office, in: &section)
    state.replace(try #require(state.question), in: &section)
    #expect(keys(section) == ["caps_lock f2"])
  }

  /// A new line with its first key only, which another line has.
  @Test func replacingWithAnIncompleteLineKeepsTheOldOneUntilItIsComplete() throws {
    var section = KeyboardSettings.defaults
    try add("caps_lock", "escape", in: &section)
    state.addLine(for: office)
    state.choose(try key("caps_lock"), for: field(.from), of: office, in: &section)
    state.replace(try #require(state.question), in: &section)
    #expect(keys(section) == ["caps_lock escape"])
    state.choose(try key("tab"), for: field(.to), of: office, in: &section)
    #expect(keys(section) == ["caps_lock tab"])
  }

  @Test func onlyTheClickLetsMacOSAsk() async throws {
    var section = KeyboardSettings.defaults
    try add("caps_lock", "escape", in: &section)
    #expect(state.waiting(in: KeyboardSettings(section)).isEmpty)
    state.addLine(for: office)
    state.choose(try key("q"), for: field(.from), of: office, in: &section)
    #expect(state.waiting(in: KeyboardSettings(section)).map(\.name) == ["q"])
    tables.settle()
    #expect(system.timesAsked == 0)

    system.answerWhenAsked = .refused
    state.allowInputMonitoring()
    for _ in 1...500 where state.isAsking || state.status.inputMonitoring != .refused {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(system.timesAsked == 1 && state.status.inputMonitoring == .refused)
    #expect(state.mayNeedRestart)
    for _ in 1...3 { tables.look() }
    #expect(system.timesAsked == 1, "never again by itself")
  }

  @Test func aFieldPausesTheChangesUntilTheKeyIsUp() async throws {
    system.plugIn(KeyBench.office)
    tables.wish([office.id: [KeyChange(from: try key("caps_lock"), to: try key("escape"))]])
    tables.start { _ in }
    let page = Task { await state.whilePageIsShown() }
    defer { page.cancel() }
    while !state.isShown { await Task.yield() }
    state.wait(for: field(.from)) { _, _ in }
    for _ in 1...500 where !state.isPaused { try await Task.sleep(for: .milliseconds(10)) }
    #expect(system.keyboard(1)?.counts == [])
    let code = UInt16(kVK_Command)
    let command = try key("left_command")
    #expect(state.take(.key(code: code, command, isDown: true)) == nil)
    tables.settle()
    #expect(system.keyboard(1)?.counts == [])
    let taken = try #require(state.take(.key(code: code, command, isDown: false)))
    #expect(taken.0 == command && taken.1 == field(.from) && state.field == nil)
    tables.settle()
    #expect(system.keyboard(1)?.counts == [Key.line("caps_lock", "escape")])
  }

  enum End: CaseIterable {
    case keyboardGone, pageGone, windowLeft, windowClosed, minimised, appLeft
  }

  @Test(arguments: End.allCases) func nothingWaitsOnceTheUserIsElsewhere(end: End) async throws {
    let keyboard = system.plugIn(KeyBench.office)
    tables.wish([office.id: [KeyChange(from: try key("caps_lock"), to: try key("escape"))]])
    tables.start { _ in }
    state.wait(for: field(.from)) { _, _ in }
    #expect(state.field == nil && !state.isListening, "the page is not shown")

    let page = Task { await state.whilePageIsShown() }
    defer { page.cancel() }
    for _ in 1...500 where !state.isShown || state.status.connected.isEmpty {
      try await Task.sleep(for: .milliseconds(10))
    }
    state.wait(for: field(.from)) { _, _ in }
    tables.settle()
    #expect(state.isListening && system.keyboard(keyboard)?.counts == [])

    func post(_ name: Notification.Name) {
      center.post(name: name, object: nil)
    }
    switch end {
    case .keyboardGone:
      system.unplug(keyboard)
      tables.look()
    case .pageGone: page.cancel()
    case .windowLeft: post(NSWindow.didResignKeyNotification)
    case .windowClosed: post(NSWindow.willCloseNotification)
    case .minimised: post(NSWindow.didMiniaturizeNotification)
    case .appLeft: post(NSApplication.didResignActiveNotification)
    }
    for _ in 1...500 where state.field != nil { try await Task.sleep(for: .milliseconds(10)) }
    #expect(state.field == nil && !state.isListening)
    tables.settle()
    #expect(end == .keyboardGone || system.keyboard(keyboard)?.counts.count == 1)
  }

  @Test func whatNoKeyGivesIsNamedNowAndForLater() async throws {
    func lost(_ changes: [(String, String)]) throws -> [[String]] {
      let changes = try changes.map { KeyChange(from: try key($0.0), to: try key($0.1)) }
      let lost = state.lost(by: changes)
      return [lost.atLast.map(\.name), lost.untilAllowed.map(\.name)]
    }
    let swap = [("escape", "grave"), ("grave", "escape")]
    #expect(try lost(swap) == [[], []], "neither half counts yet")
    #expect(
      state.waiting(in: try swap.map { KeyChange(from: try key($0.0), to: try key($0.1)) })
        .map(\.name) == ["escape", "grave"])
    // Not a swap: the letter brings Escape back only with the permission.
    let moved = [("escape", "tab"), ("q", "escape")]
    #expect(try lost(moved) == [[], ["escape"]])
    #expect(try lost([("escape", "tab")]) == [["escape"], []])
    system.allow(.allowed)
    tables.look()
    for _ in 1...500 where state.status.inputMonitoring != .allowed {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(try lost(moved) == [[], []])
  }
}

struct KeyCaptureTests {
  private let tab = Key(named: "tab")

  @Test func onlyTheKeyThatWentDownCounts() {
    var capture = KeyCapture()
    #expect(capture.take(.key(code: 36, Key(named: "return"), isDown: false)) == nil)
    #expect(capture.take(.key(code: 48, tab, isDown: true)) == nil)
    #expect(capture.take(.key(code: 0, Key(named: "a"), isDown: true)) == nil)
    #expect(capture.take(.key(code: 0, Key(named: "a"), isDown: false)) == nil)
    #expect(capture.take(.key(code: 48, tab, isDown: false)) == tab)
  }

  @Test func aKeyThatCannotChangeIsToldAndAnotherCanFollow() {
    var capture = KeyCapture()
    #expect(capture.take(.key(code: 63, nil, isDown: true)) == nil)
    #expect(capture.step == .notThatOne)
    #expect(capture.take(.key(code: 63, nil, isDown: false)) == nil)
    #expect(capture.take(.mediaKey) == nil && capture.step == .notThatOne)
    #expect(capture.take(.key(code: 48, tab, isDown: true)) == nil)
    #expect(capture.take(.key(code: 48, tab, isDown: false)) == tab)
  }

  @Test func capsLockHasToBeOffAgain() {
    var capture = KeyCapture()
    #expect(capture.take(.capsLock(isOn: true)) == nil)
    #expect(capture.step == .capsLockIsOn)
    #expect(capture.take(.capsLock(isOn: false))?.name == "caps_lock")
  }

  @Test func everyKeyOfAnAppleKeyboardHasItsNumber() {
    let known = Set((0..<128).compactMap { Key(code: $0, onISOKeyboard: false) })
    #expect(Key.all.filter { !known.contains($0) }.map(\.name) == [])
    #expect(Key(code: 50, onISOKeyboard: false)?.name == "grave")
    #expect(Key(code: 50, onISOKeyboard: true)?.name == "iso_section")
    #expect(Key(code: 10, onISOKeyboard: true)?.name == "grave")
    #expect(Key(code: UInt16(kVK_Function), onISOKeyboard: false) == nil)
  }

  /// Two keys with one name could not be told apart on the page.
  @MainActor @Test func everyKeyHasATitleOfItsOwn() {
    #expect(Set(Key.all.map(\.title)).count == Key.all.count)
  }
}

struct KeyboardSettingsTests {
  private func section(_ keyboards: String) throws -> SettingsSection {
    let folder = TestFolder()
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    let file = SettingsFile(folder: folder.url)
    try Data(#"{"version": 1, "keyboard": {"key_changes": {"keyboards": \#(keyboards)}}}"#.utf8)
      .write(to: file.url)
    guard case .settings(let all) = file.read() else { throw CocoaError(.fileReadCorruptFile) }
    return all[section: "keyboard"]
  }

  @Test func whatIsWrongIsNamedAndTheRestCounts() throws {
    let section = try section(
      """
      {"built_in": {"name": "Mine", "keys": {"caps_lock": "escape", "f1": "f1", "x1": "f2",
        "f3": "nothing", "f4": 5}},
       "1111:22": {"keys": {}}, "1111:002A": {}, "1111:002a": {"keys": 3, "name": 4, "colour": 1},
       "1111:0023": 7}
      """)
    let settings = KeyboardSettings(section)
    #expect(settings.keyboards["built_in"]?.changes.map(\.from.name) == ["caps_lock"])
    let part = "key_changes.keyboards."
    #expect(
      Set(KeyboardSettings.unusable(in: section))
        == Set(
          [
            "1111:0023", "1111:002A", "1111:002a.keys", "1111:002a.name", "1111:22",
            "built_in.keys.f1", "built_in.keys.f3", "built_in.keys.f4", "built_in.keys.x1",
          ].map { part + $0 }))
  }

  @Test func whatTheAppDoesNotKnowSurvives() throws {
    var section = try section(
      #"{"1111:0022": {"keys": {"f1": "f2", "new_key": "f3"}, "colour": "red"}}"#)
    let office = KeyboardStatus.Keyboard(id: KeyBench.officeID, name: "Office")
    KeyboardSettings.change(office, Key(named: "f1"), to: nil, in: &section)
    let keyboard = section[section: "key_changes"][section: "keyboards"][section: office.id]
    #expect(keyboard.text("colour") == "red")
    #expect(keyboard[section: "keys"].names == ["new_key"])
  }
}
