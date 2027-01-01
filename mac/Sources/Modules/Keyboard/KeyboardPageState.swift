import AppKit
import InputCore
import Observation
import SettingsStorage

/// What the page knows and asks beyond what stands in the settings.
@MainActor @Observable
final class KeyboardPageState {
  typealias Keyboard = KeyboardStatus.Keyboard

  /// One of the two fields of a line. `line` is the key that it changes, or nil
  /// for a line that is not complete yet.
  struct Field: Hashable {
    enum Side { case from, to }
    var keyboard: String
    var line: Key?
    var side: Side
  }

  struct Draft: Equatable {
    var from: Key?
    var to: Key?
  }

  /// The key already becomes something else on this keyboard.
  struct Question: Equatable {
    var keyboard: Keyboard
    var change: KeyChange
    /// The line that gets the key, or nil for the new one.
    var line: Key?
  }

  private(set) var status = KeyboardStatus()
  /// The field that waits for a key.
  private(set) var field: Field?
  private(set) var capture = KeyCapture()
  /// The changes are paused by now, so what comes is what was pressed.
  @ObservationIgnored private(set) var isPaused = false
  /// By keyboard.
  private(set) var drafts: [String: Draft] = [:]
  private(set) var question: Question?
  /// Where a key was chosen to become itself.
  private(set) var changesNothing: String?
  /// macOS was asked, and has not answered yet.
  private(set) var isAsking = false
  /// The user has done something about the permission, and it is still missing.
  private(set) var mayNeedRestart = false

  @ObservationIgnored private let tables: KeyTables
  /// It may be shown again before the last time is over.
  @ObservationIgnored private var timesShown = 0
  var isShown: Bool { timesShown > 0 }
  /// Another one in tests, where windows come and go beside this page.
  @ObservationIgnored var center = NotificationCenter.default
  @ObservationIgnored private var monitor: Any?
  @ObservationIgnored private var observers: [any NSObjectProtocol] = []

  init(tables: KeyTables) {
    self.tables = tables
    tables.tellPage { [weak self] status in
      Task { @MainActor in self?.take(status) }
    }
  }

  private func take(_ new: KeyboardStatus) {
    func isHere(_ id: String, in status: KeyboardStatus) -> Bool {
      status.connected.contains { $0.id == id }
    }
    if let id = field?.keyboard, isHere(id, in: status), !isHere(id, in: new) { stopWaiting() }
    status = new
  }

  /// Runs until the page goes, and ends with it whatever the page began: a field
  /// waits for a key only meanwhile. macOS does not tell of everything, so it also
  /// looks for keyboards.
  func whilePageIsShown() async {
    timesShown += 1
    defer {
      timesShown -= 1
      stopWaiting()
      question = nil
    }
    while !Task.isCancelled {
      tables.lookSoon()
      try? await Task.sleep(for: .seconds(2))
    }
  }

  // MARK: The lines

  func addLine(for keyboard: Keyboard) { drafts[keyboard.id] = Draft() }

  func removeLine(_ line: Key?, of keyboard: Keyboard, in section: inout SettingsSection) {
    stopWaiting()
    changesNothing = nil
    guard let line else {
      drafts[keyboard.id] = nil
      return
    }
    KeyboardSettings.change(keyboard, line, to: nil, in: &section)
  }

  /// The key for a field. It counts once its line is complete.
  func choose(
    _ key: Key, for field: Field, of keyboard: Keyboard, in section: inout SettingsSection
  ) {
    changesNothing = nil
    let changes = KeyboardSettings(section).keyboards[keyboard.id]?.changes ?? []
    var draft = drafts[keyboard.id] ?? Draft()
    if let line = field.line {
      draft = Draft(from: line, to: changes.first { $0.from == line }?.to)
    }
    if field.side == .from { draft.from = key } else { draft.to = key }
    if draft.from == draft.to {
      changesNothing = keyboard.id
      return
    }
    if field.side == .from, key != field.line,
      let taken = changes.first(where: { $0.from == key })
    {
      question = Question(keyboard: keyboard, change: taken, line: field.line)
      return
    }
    put(draft, in: field.line, of: keyboard, in: &section)
  }

  func leaveAsItIs() { question = nil }

  func replace(_ question: Question, in section: inout SettingsSection) {
    self.question = nil
    let changes = KeyboardSettings(section).keyboards[question.keyboard.id]?.changes ?? []
    let to =
      question.line.map { line in changes.first { $0.from == line }?.to }
      ?? drafts[question.keyboard.id]?.to
    put(
      Draft(from: question.change.from, to: to), in: question.line, of: question.keyboard,
      in: &section)
  }

  private func put(
    _ draft: Draft, in line: Key?, of keyboard: Keyboard, in section: inout SettingsSection
  ) {
    guard let from = draft.from, let to = draft.to else {
      drafts[keyboard.id] = draft
      return
    }
    if line == nil { drafts[keyboard.id] = nil }
    KeyboardSettings.change(keyboard, line, to: KeyChange(from: from, to: to), in: &section)
  }

  // MARK: Waiting for a key

  /// Any of these ends the wait, whoever posts it.
  private static let ends = [
    NSWindow.didResignKeyNotification, NSWindow.willCloseNotification,
    NSWindow.didMiniaturizeNotification, NSApplication.didResignActiveNotification,
  ]
  /// A key that is pressed now in a window of this app goes to the field.
  var isListening: Bool { monitor != nil }

  /// Meanwhile all keys do what they did, or the field would read what they have
  /// become. Only what is pressed in the windows of this app counts, and it does
  /// nothing else there.
  func wait(for field: Field, _ chosen: @escaping (Key, Field) -> Void) {
    stopWaiting()
    guard isShown else { return }
    self.field = field
    capture = KeyCapture()
    tables.setPaused(true) { [weak self] in
      Task { @MainActor in if self?.field == field { self?.isPaused = true } }
    }
    observers = Self.ends.map { name in
      center.addObserver(forName: name, object: nil, queue: nil) {
        [weak self] _ in MainActor.assumeIsolated { self?.stopWaiting() }
      }
    }
    monitor = NSEvent.addLocalMonitorForEvents(matching: KeyCapture.Press.events) { event in
      guard let press = KeyCapture.Press(event) else {
        return event.type == .keyDown ? nil : event
      }
      if let (key, field) = self.take(press) { chosen(key, field) }
      return nil
    }
  }

  /// Returns the key and its field once it is there.
  func take(_ press: KeyCapture.Press) -> (Key, Field)? {
    guard isPaused, let field, let key = capture.take(press) else { return nil }
    stopWaiting()
    return (key, field)
  }

  func stopWaiting() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    for observer in observers { center.removeObserver(observer) }
    observers = []
    guard field != nil else { return }
    field = nil
    isPaused = false
    tables.setPaused(false)
  }

  // MARK: The permission

  /// Changes that wait for Input Monitoring, also one that is being made.
  func waiting(in settings: KeyboardSettings) -> [Key] {
    guard status.inputMonitoring != .allowed else { return [] }
    let keys = settings.changes.values.flatMap(waiting(in:)) + restricted(in: settings)
    return Set(keys).sorted()
  }

  /// `changes` are all of one keyboard.
  func waiting(in changes: [KeyChange]) -> [Key] {
    status.inputMonitoring == .allowed ? [] : KeyChange.waiting(in: changes).map(\.from)
  }

  /// The important keys that nothing on the keyboard gives.
  struct Lost: Equatable {
    /// Once all changes count.
    var atLast: [Key]
    /// And those that come back with the changes that wait.
    var untilAllowed: [Key]
  }

  func lost(by changes: [KeyChange]) -> Lost {
    let waiting = waiting(in: changes)
    let atLast = Key.lost(by: changes)
    let now = Key.lost(by: changes.filter { !waiting.contains($0.from) })
    return Lost(atLast: atLast, untilAllowed: now.filter { !atLast.contains($0) })
  }

  func restricted(in settings: KeyboardSettings) -> [Key] {
    let keys = settings.changes.values.joined().map(\.from) + drafts.values.compactMap(\.from)
    return Set(keys.filter(\.isRestricted)).sorted()
  }

  /// The user wants macOS to ask, or to go where it is decided. macOS asks only
  /// once, so after a refusal only System Settings help.
  func allowInputMonitoring() {
    guard !isAsking else { return }
    if status.inputMonitoring == .refused {
      mayNeedRestart = true
      if let place = Self.inputMonitoringSettings { NSWorkspace.shared.open(place) }
      return
    }
    isAsking = true
    tables.askForInputMonitoring {
      Task { @MainActor in
        self.isAsking = false
        self.mayNeedRestart = true
      }
    }
  }

  private static let inputMonitoringSettings = URL(
    string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
}
