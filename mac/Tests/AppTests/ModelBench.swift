import DeveloperKit
import Foundation
import InputCore
import KeyboardModule
import ModuleKit
import MouseModule
import ScrollGate
import SwiftUI
import Synchronization
import TrackpadModule

@testable import Actions
@testable import Host
@testable import InputManager
@testable import SettingsStorage

/// ⌘T, down and up.
let newTab: [Input] = [
  .key(Shortcut(17, .maskCommand), isDown: true),
  .key(Shortcut(17, .maskCommand), isDown: false),
]

/// The whole app without its windows. Only the ends are made up: the trackpad,
/// the event tap, the desktop, the permission, the login item and the folder.
@MainActor
final class ModelBench {
  let clock = ManualClock(startingAtMs: 10_000)
  let touches = MadeUpTrackpad.Player()
  let scrolling = MadeUpTap.Player()
  let desktop: WrittenDesktop
  let login: MadeUpLogin
  let keyboards = MadeUpKeyboards()
  let testFolder: TestFolder
  var folder: URL { testFolder.url }
  let model: AppModel
  /// As in the app, touch reports that change nothing may wait for a while.
  var letsReportsWait = false
  private let user: User
  private let log = Log()
  /// What the app wrote into its log.
  var logLines: [String] { log.lines.withLock { $0 } }

  private final class Log: Sendable { let lines = Mutex<[String]>([]) }

  @MainActor private final class User { var allows = true }

  /// The settings have a gesture for every test: two fingers more than usual go
  /// up for a new tab.
  init(
    login: LoginState = .notHere, wantsLogin: Bool = true, allows: Bool = true,
    testFolder: TestFolder = TestFolder(),
    savesForSure: Bool = true,
    makeCore: @escaping AppModel.MakeCore = { try GestureCore(settings: $0) }
  ) {
    self.testFolder = testFolder
    desktop = WrittenDesktop(clock: clock)
    let user = User()
    user.allows = allows
    self.user = user
    self.login = MadeUpLogin(login)
    let entries: [any ModuleEntry] = [
      TouchEntry(player: touches, clock: clock), WheelEntry(),
      KeyboardEntry(
        folder: testFolder.url, system: keyboards,
        log: { [log] line in log.lines.withLock { $0.append(line) } }),
    ]
    var first = AppSettings(defaultsOf: entries)
    first.opensAtLogin = wantsLogin
    first.file[section: "trackpad"][section: "four_finger_swipes"][section: "up"].set(
      "action", to: "new_tab")
    var file = SettingsFile(folder: testFolder.url)
    if !savesForSure { file.makeSure = { _ in true } }
    let keeper = SettingsKeeper(
      file: file, defaults: first.file, first: { first.file })
    let (clock, scrolling) = (clock, scrolling)
    model = AppModel(
      entries: entries, keeper: keeper, startNews: nil,
      permission: Permission(everyS: 0.02, isTrusted: { user.allows }), loginItem: self.login,
      desktop: desktop,
      scrollGate: ScrollGate(clock: clock, makeTap: { MadeUpTap(player: scrolling) }),
      clock: clock, makeCore: makeCore,
      log: { [log] line in log.lines.withLock { $0.append(line) } })
  }

  static func running(
    savesForSure: Bool = true,
    makeCore: @escaping AppModel.MakeCore = { try GestureCore(settings: $0) }
  ) async -> ModelBench {
    let bench = ModelBench(savesForSure: savesForSure, makeCore: makeCore)
    await bench.model.start()
    bench.settle()
    bench.clock.advance(toMs: 20_000)
    return bench
  }

  func entry(_ id: String) -> any ModuleEntry { model.entries.first { $0.id == id }! }

  func allow(_ allows: Bool) {
    user.allows = allows
    scrolling.allow(allows)
  }

  /// In another way than the app: from what it has saved.
  var saved: AppSettings? {
    guard case .settings(let settings) = SettingsFile(folder: folder).read() else { return nil }
    return AppSettings(file: settings)
  }

  func touch(_ fingers: Int, atMs: Double, up: Float = 0, on trackpad: UInt64 = 1) {
    clock.advance(toMs: atMs)
    let points = (0..<fingers).map { Point(x: 0.3 + Float($0) * 0.1, y: 0.4 + up) }
    touches.touch(
      TouchReport(atMs: atMs, device: trackpad, fingers: Int32(fingers), points: points))
    settleHost()
  }

  private func settleHost() {
    if letsReportsWait { model.host.queue.sync {} } else { model.host.settle() }
  }

  func swipeUp(atMs: Double, on trackpad: UInt64 = 1) {
    for step in 0...10 {
      touch(4, atMs: atMs + Double(step) * 8, up: Float(step) * 0.02, on: trackpad)
    }
    lift(atMs: atMs + 88, on: trackpad)
  }

  /// A gesture is judged when the first finger is gone while others are left.
  func lift(atMs: Double, on trackpad: UInt64 = 1) {
    touch(3, atMs: atMs, up: 0.2, on: trackpad)
    touch(0, atMs: atMs + 8, on: trackpad)
  }

  /// Twice, as a module that starts tells the Host what it needs.
  func settle() {
    settleHost()
    settleHost()
  }

  /// What the actions have done, once all are over.
  func finish() -> [Input] {
    model.host.settle()
    model.actions.settle()
    model.shutDown()
    return desktop.inputs
  }

  /// Whatever has happened so far has led to all that it leads to.
  func settleAll() {
    settle()
    model.actions.settle()
  }

  var fingersScroll: Bool { scrolling.send(.trackpadScroll(up: 5)) }
}

/// The trackpad with its real settings, but played touches.
private struct TouchEntry: ModuleEntry {
  let player: MadeUpTrackpad.Player
  let clock: ManualClock
  private let real = TrackpadEntry()

  init(player: MadeUpTrackpad.Player, clock: ManualClock) {
    (self.player, self.clock) = (player, clock)
  }

  var id: String { real.id }
  var pageTitle: String { real.pageTitle }
  var title: String { real.title }
  var symbol: String { real.symbol }
  var isOnAtFirst: Bool { real.isOnAtFirst }
  var defaults: SettingsSection { real.defaults }
  func makeModule() -> sending any Module {
    TrackpadModule(
      source: MadeUpTrackpad(player: player), clock: clock,
      deviceWatch: MadeUpDeviceWatch(player: player))
  }
  func add(_ section: SettingsSection, to choices: inout GestureChoices) {
    real.add(section, to: &choices)
  }
  func unusable(in section: SettingsSection) -> [String] { real.unusable(in: section) }
  func page(_ section: Binding<SettingsSection>) -> AnyView { real.page(section) }
}

private struct WheelEntry: ModuleEntry {
  private let real = MouseEntry()
  var id: String { real.id }
  var pageTitle: String { real.pageTitle }
  var title: String { real.title }
  var symbol: String { real.symbol }
  var isOnAtFirst: Bool { real.isOnAtFirst }
  func makeModule() -> sending any Module { MouseModule(direction: AlwaysNatural()) }
  func page(_ section: Binding<SettingsSection>) -> AnyView { real.page(section) }
}

/// Writes down what is pressed. Nothing reaches the Mac.
final class WrittenDesktop: Desktop {
  private let clock: ManualClock
  private let written = Mutex<[Input]>([])
  init(clock: ManualClock) { self.clock = clock }
  var inputs: [Input] { written.withLock { $0 } }

  var clipboard: any Clipboard { BlankClipboard(desktop: self) }
  var pointer: CGPoint { .zero }
  var nowMs: Double { clock.nowMs }
  func sleep(ms: Double) {}
  func isSameAppInFront(asAtMs ms: Double) -> Bool { true }
  func post(_ input: Input) { written.withLock { $0.append(input) } }
  func notifyDock(_ message: DockMessage) {}
  func openInDefaultBrowser(_ url: URL, inBackground: Bool) {}
  func open(_ url: URL, in app: FrontApp, failed: @escaping @Sendable () -> Void) {}
  func frontApp(at point: CGPoint) -> FrontApp? { nil }
  func link(at point: CGPoint, in app: FrontApp, while isWanted: () -> Bool) -> Actions.Link? {
    nil
  }

  /// Each ⌘C puts a blank on it at once. Nobody has to wait for it, as the
  /// clock stands still meanwhile.
  private struct BlankClipboard: Clipboard {
    let desktop: WrittenDesktop
    let isReadable = true
    var changeCount: Int { desktop.inputs.count }
    let text: String? = " "
    let isEmpty = false
    func contents() -> ClipboardContents? { ClipboardContents() }
    func replace(with _: ClipboardContents) {}
  }
}

@MainActor
final class MadeUpLogin: LoginItem {
  struct Refusal: Error {}
  private(set) var state: LoginState
  private(set) var timesTurned = 0
  var refuses = false
  init(_ state: LoginState) { self.state = state }
  func turn(on: Bool) throws {
    guard state != .notHere else { return }
    timesTurned += 1
    if refuses { throw Refusal() }
    state = on ? .on : .off
  }
}
