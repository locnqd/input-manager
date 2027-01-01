import Actions
import DeveloperKit
import Foundation
import Host
import InputCore
import Testing

@testable import InputManager

/// The user changes something in the panel or in the window.
@MainActor struct AppModelTests {
  private func wait(for isTrue: () -> Bool) async throws {
    for _ in 1...500 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(isTrue())
  }

  @Test func thePanelShowsTheSymbolOfEachModule() async {
    let bench = await ModelBench.running()
    #expect(bench.model.panel.modules.map(\.symbol) == bench.model.entries.map(\.symbol))
    _ = bench.finish()
  }

  @Test func aSwipeActs() async {
    let bench = await ModelBench.running()
    bench.swipeUp(atMs: 20_000)
    #expect(bench.finish() == newTab)
  }

  enum Change: CaseIterable, Sendable {
    case off, moduleOff, swipesOff, otherAction, wheel, links

    @MainActor func make(in model: AppModel) {
      switch self {
      case .off: model.obey(.setEnabled(false))
      case .moduleOff: model.obey(.setModule("trackpad", isOn: false))
      case .swipesOff:
        model.change {
          $0.file[section: "trackpad"][section: "four_finger_swipes"].set("on", to: false)
        }
      case .otherAction:
        model.change {
          $0.file[section: "trackpad"][section: "four_finger_swipes"][section: "up"].set(
            "action", to: "refresh_page")
        }
      case .wheel: model.obey(.setModule("mouse", isOn: true))
      case .links: model.change { $0.opensLinksInBackground = true }
      }
    }
  }

  /// Whatever is changed: scrolling is free, and what was begun leads to nothing.
  @Test(arguments: Change.allCases)
  func aChangeInTheMiddleOfASwipe(change: Change) async {
    let bench = await ModelBench.running()
    for step in 0...10 { bench.touch(4, atMs: 20_000 + Double(step) * 8, up: Float(step) * 0.02) }
    #expect(!bench.fingersScroll)
    change.make(in: bench.model)
    bench.settle()
    #expect(bench.fingersScroll)
    #expect(bench.scrolling.send(.trackpadScroll(up: 5, isMomentum: true)))
    bench.touch(4, atMs: 20_088, up: 0.22)
    #expect(bench.fingersScroll, "the rest of the same touch counts for nothing")
    bench.lift(atMs: 20_096)
    bench.clock.advance(toMs: 25_000)
    #expect(bench.finish().isEmpty)
  }

  @Test(arguments: Change.allCases)
  func aChangeWhileWhatRollsOnIsHeldBack(change: Change) async {
    let bench = await ModelBench.running()
    bench.swipeUp(atMs: 20_000)
    #expect(!bench.scrolling.send(.trackpadScroll(up: 5, isMomentum: true)))
    change.make(in: bench.model)
    bench.settle()
    #expect(bench.scrolling.send(.trackpadScroll(up: 5, isMomentum: true)))
    bench.model.shutDown()
  }

  @Test func theNewSettingCountsForTheNextTouchAndIsSaved() async {
    let bench = await ModelBench.running()
    Change.otherAction.make(in: bench.model)
    bench.swipeUp(atMs: 20_000)
    let refresh = Shortcut(15, .maskCommand)
    #expect(bench.saved == bench.model.settings.saved)
    #expect(
      bench.finish() == [.key(refresh, isDown: true), .key(refresh, isDown: false)])
  }

  @Test func whatIsSwitchedOffStaysOffAtTheNextStart() async throws {
    let bench = await ModelBench.running()
    bench.model.obey(.setEnabled(false))
    bench.model.shutDown()

    let next = ModelBench(testFolder: bench.testFolder)
    await next.model.start()
    next.settle()
    try await wait { next.model.panel.modules.count == next.model.entries.count }
    #expect(!next.model.panel.isEnabled && !next.touches.isOpen && !next.scrolling.isOpen)
    next.model.obey(.setEnabled(true))
    next.settle()
    #expect(next.touches.isOpen && next.scrolling.isOpen)
    next.model.shutDown()
  }

  @Test func withoutThePermissionNothingRuns() async throws {
    let bench = ModelBench(allows: false)
    await bench.model.start()
    bench.settle()
    #expect(!bench.touches.isOpen && !bench.scrolling.isOpen)
    #expect(!bench.model.panel.isActive)
    for allows in [true, false] {
      bench.allow(allows)
      try await wait { bench.model.panel.isActive == allows && bench.scrolling.isOpen == allows }
      #expect(bench.model.settings.isEnabled, "what the user chose stays")
    }
    bench.model.shutDown()
  }

  @Test func scrollingThatGaveUpCanBeTriedAgain() async throws {
    let bench = await ModelBench.running()
    for _ in 1...3 { bench.scrolling.switchOff() }
    try await wait { !bench.model.panel.notices.isEmpty }
    #expect(bench.model.panel.notices.flatMap(\.buttons).map(\.command) == [.tryScrollingAgain])
    bench.model.obey(.tryScrollingAgain)
    try await wait { bench.model.panel.notices.isEmpty }
    #expect(bench.scrolling.isOpen)
    bench.model.shutDown()
  }

  @Test func touchDetectionIsRestarted() async throws {
    let bench = await ModelBench.running()
    let before = bench.touches.timesStarted
    bench.model.restartTouchDetection()
    try await wait { bench.touches.timesStarted == before + 1 }
    bench.model.shutDown()
  }

  @Test func anActionOnTrialRunsLaterAndOnlyOnce() async throws {
    let bench = await ModelBench.running()
    bench.model.tryAction(.newTab, afterS: 0.05)
    bench.model.tryAction(.newTab, afterS: 0.05)
    #expect(bench.model.actionOnTrial == .newTab)
    #expect(bench.desktop.inputs.isEmpty)
    try await wait { bench.model.actionOnTrial == nil }
    #expect(bench.finish() == newTab)
  }

  /// It would run on waking up, or for somebody else.
  @Test(arguments: [true, false])
  func anActionOnTrialDoesNotOutliveSleepOrAnotherUser(sleeps: Bool) async throws {
    let bench = await ModelBench.running()
    bench.model.tryAction(.newTab, afterS: 0.05)
    if sleeps { bench.model.macFallsAsleep() } else { bench.model.setAway(true) }
    try await wait { bench.model.actionOnTrial == nil }
    #expect(bench.finish().isEmpty)
  }

  // MARK: Opening at login

  @Test(arguments: [
    (LoginState.off, true, LoginState.on, 1), (.off, false, .off, 0), (.on, true, .on, 0),
    (.offInSystemSettings, true, .offInSystemSettings, 0), (.notHere, true, .notHere, 0),
  ])
  func atItsStartTheAppAsksToBeOpenedAtLogin(
    before: LoginState, isWanted: Bool, after: LoginState, times: Int
  ) async {
    let bench = ModelBench(login: before, wantsLogin: isWanted)
    await bench.model.start()
    #expect(bench.model.loginState == after)
    #expect(bench.login.timesTurned == times)
    bench.model.shutDown()
  }

  /// The file is damaged, newer or out of reach.
  @Test(arguments: [#"{"app": {"opens"#, #"{"version": 2}"#, nil], [LoginState.off, .on])
  func withoutTheSettingsOfTheUserTheLoginItemStays(text: String?, before: LoginState) async throws
  {
    let folder = TestFolder()
    let file = folder.url.appending(path: "settings.json")
    try FileManager.default.createDirectory(
      at: text == nil ? file : folder.url, withIntermediateDirectories: true)
    if let text { try Data(text.utf8).write(to: file) }
    for _ in 1...2 {
      let bench = ModelBench(login: before, testFolder: folder)
      await bench.model.start()
      #expect(bench.login.state == before)
      #expect(bench.login.timesTurned == 0)
      #expect(bench.model.settings.opensAtLogin == (before == .on))
      bench.model.obey(.saveAnyway)
      bench.model.shutDown()
    }
  }

  @Test func theUserSwitchesItOffForGood() async {
    let bench = ModelBench(login: .on)
    bench.model.setOpensAtLogin(false)
    #expect(bench.model.loginState == .off)
    #expect(bench.saved?.opensAtLogin == false)

    bench.login.refuses = true
    bench.model.setOpensAtLogin(true)
    #expect(bench.model.loginState == .off)
    #expect(bench.model.loginProblem != nil)
  }
}

extension AppSettings {
  /// As it comes back from the file.
  var saved: Self {
    var settings = self
    settings.file.set("version", to: 1)
    return settings
  }
}
