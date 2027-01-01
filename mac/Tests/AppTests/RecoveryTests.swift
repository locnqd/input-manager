import DeveloperKit
import Foundation
import InputCore
import Testing

@testable import Actions
@testable import InputManager

/// What goes wrong while the app runs, and how it gets over it.
@MainActor struct RecoveryTests {
  private func wait(_ isDone: () -> Bool) async throws {
    for _ in 1...500 where !isDone() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(isDone())
  }

  // MARK: The core

  /// Each swipe has 13 reports.
  private func bench(failingAfter reports: Int) async -> ModelBench {
    await ModelBench.running(makeCore: { try FailingCore($0, afterReports: reports) })
  }

  @Test func oneFaultOfTheCoreCostsOneSwipe() async throws {
    let bench = await bench(failingAfter: 20)
    bench.swipeUp(atMs: 21_000)
    for step in 0...10 { bench.touch(4, atMs: 23_000 + Double(step) * 8, up: Float(step) * 0.02) }
    #expect(bench.fingersScroll)
    bench.lift(atMs: 23_088)
    bench.swipeUp(atMs: 25_000)
    #expect(bench.finish() == newTab + newTab)
    #expect(bench.logLines.contains { $0.hasPrefix("core: fault 1") })
  }

  @Test func threeFaultsOfTheCoreSwitchTheModuleOffUntilTheUserTriesAgain() async throws {
    let bench = await bench(failingAfter: 5)
    for index in 0..<3 {
      #expect(bench.touches.isOpen)
      bench.swipeUp(atMs: 21_000 + Double(index) * 2000)
      #expect(bench.fingersScroll)
    }
    #expect(!bench.touches.isOpen && !bench.scrolling.isOpen)
    try await wait { bench.model.panel.modules.contains { $0.hasProblem } }
    #expect(
      bench.model.panel.modules.first { $0.id == "trackpad" }?.state
        == "Stopped after repeated faults")
    #expect(!bench.model.panel.isActive)
    bench.model.obey(.tryModuleAgain("trackpad"))
    try await wait { bench.touches.isOpen }
    #expect(bench.finish().isEmpty)
  }

  // MARK: Sleep

  /// macOS tells that the Mac goes to sleep, but not that it woke up.
  @Test(arguments: ["panel", "switch", "button"])
  func whoeverClicksProvesThatTheMacIsAwake(what: String) async throws {
    let bench = await ModelBench.running()
    try await wait { bench.model.panel.isActive }
    bench.model.macFallsAsleep()
    #expect(!bench.touches.isOpen && !bench.model.panel.isActive)
    switch what {
    case "panel": bench.model.lookAgain()
    case "switch": bench.model.change { $0.opensLinksInBackground.toggle() }
    default: bench.model.obey(.tryScrollingAgain)
    }
    bench.settle()
    #expect(bench.touches.isOpen)
    try await wait { bench.model.panel.isActive }
    bench.swipeUp(atMs: 21_000)
    #expect(bench.finish() == newTab)
  }

  /// The app looks at the permission and at the file by itself, also in the
  /// moments between the notice and the sleep.
  @Test func whatHappensWithoutTheUserWakesNothing() async throws {
    let bench = await ModelBench.running()
    bench.model.macFallsAsleep()
    bench.allow(false)
    bench.allow(true)
    try text(bench).replacing("new_tab", with: "refresh_page")
      .write(to: file(bench), atomically: true, encoding: .utf8)
    try await wait { bench.logLines.contains { $0.contains("somebody changed it") } }
    bench.settle()
    #expect(!bench.touches.isOpen && !bench.scrolling.isOpen && bench.model.isAsleep)
    bench.model.shutDown()
  }

  // MARK: The settings file

  private func text(_ bench: ModelBench) throws -> String {
    try String(contentsOf: file(bench), encoding: .utf8)
  }
  private func file(_ bench: ModelBench) -> URL { bench.folder.appending(path: "settings.json") }

  enum Way: CaseIterable, Sendable { case writesInto, replaces, behindALink }

  @Test(arguments: Way.allCases)
  func aGoodChangeByHandCountsAtOnce(way: Way) async throws {
    let bench = await ModelBench.running()
    let changed = try text(bench).replacing("new_tab", with: "refresh_page")
    switch way {
    case .writesInto:
      let handle = try FileHandle(forWritingTo: file(bench))
      try handle.truncate(atOffset: 0)
      try handle.write(contentsOf: Data(changed.utf8))
      try handle.close()
    case .replaces:
      try changed.write(to: file(bench), atomically: true, encoding: .utf8)
    case .behindALink:
      let real = bench.folder.appending(path: "elsewhere")
      try FileManager.default.createDirectory(at: real, withIntermediateDirectories: false)
      let target = real.appending(path: "mine.json")
      try FileManager.default.moveItem(at: file(bench), to: target)
      try FileManager.default.createSymbolicLink(at: file(bench), withDestinationURL: target)
      // The app has to find out where the link leads.
      try await Task.sleep(for: .seconds(1))
      try changed.write(to: target, atomically: false, encoding: .utf8)
    }
    try await wait { bench.logLines.contains { $0.contains("somebody changed it") } }
    bench.settle()
    bench.swipeUp(atMs: 21_000)
    let refresh = Shortcut(15, .maskCommand)
    #expect(bench.finish() == [.key(refresh, isDown: true), .key(refresh, isDown: false)])
    #expect(try text(bench) == changed)
  }

  @Test func aBrokenChangeByHandIsLeftAloneUntilItIsInOrder() async throws {
    let bench = await ModelBench.running()
    var told: [String] = []
    bench.model.tell = { told.append($0) }
    let good = try text(bench)
    let half = String(good.dropLast(20))
    try half.write(to: file(bench), atomically: false, encoding: .utf8)
    try await wait { !bench.model.panel.notices.isEmpty }
    #expect(told.count == 1)
    #expect(bench.model.fileNotice?.buttons.first?.command == .saveAnyway)
    // A change in the window counts, but not in the file.
    bench.model.change { $0.opensLinksInBackground = true }
    #expect(bench.model.settings.opensLinksInBackground)
    #expect(try text(bench) == half)
    bench.swipeUp(atMs: 21_000)

    try good.write(to: file(bench), atomically: false, encoding: .utf8)
    try await wait { bench.model.panel.notices.isEmpty }
    #expect(!bench.model.settings.opensLinksInBackground, "the file wins")
    #expect(bench.finish() == newTab)
  }

  @Test func whatTheFileSaysInAWrongWayIsNamedAndKept() async throws {
    let folder = TestFolder()
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    let old = """
      {"app": {"enabled": "false", "opens_at_login": "no"},
       "actions": {"opens_links_in_background": true},
       "trackpad": {"four_finger_taps": {"on": 0, "once": "copy", "twice": {"action": "jump"}},
                    "taps": {"window_ms": "500", "at_most_ms": 5000}}}
      """
    try Data(old.utf8).write(to: folder.url.appending(path: "settings.json"))
    let bench = ModelBench(login: .off, testFolder: folder)
    #expect(bench.model.hasStartNews)
    await bench.model.start()
    #expect(bench.login.state == .off, "nobody knows what the user decided")
    #expect(bench.model.settings.isEnabled && bench.model.settings.opensLinksInBackground)
    let names = [
      "app.enabled", "app.opens_at_login", "trackpad.four_finger_taps.on",
      "trackpad.four_finger_taps.once", "trackpad.taps.window_ms", "trackpad.taps.at_most_ms",
      "trackpad.four_finger_taps.twice.action",
    ]
    #expect(
      bench.logLines.contains("settings file: cannot use \(names.joined(separator: ", "))"))
    let notice = try #require(bench.model.fileNotice)
    #expect(bench.model.panel.notices.contains(notice))
    #expect(notice.text.contains("“app.enabled”") && notice.text.contains("and 3 more"))
    #expect(try text(bench) == old)

    let others = {
      try FileManager.default.contentsOfDirectory(atPath: folder.url.path)
        .filter { $0.hasPrefix("settings ") }
    }
    // This writes over nothing of it.
    bench.model.change { $0.opensLinksInBackground = false }
    #expect(try others().isEmpty)
    let before = try text(bench)
    bench.model.change {
      $0.file[section: "trackpad"][section: "four_finger_taps"][section: "once"].set(
        "action", to: "paste")
    }
    let kept = try #require(try others().first)
    #expect(
      try String(contentsOf: folder.url.appending(path: kept), encoding: .utf8) == before)
    #expect(before.contains(#""once" : "copy""#))
    bench.model.change { $0.isEnabled = false }
    #expect(bench.model.fileNotice != nil, "the rest is still there")
    bench.model.shutDown()
  }

  @Test func aWrongEntryByHandIsToldOnceAndGoesAwayWhenItIsInOrder() async throws {
    let bench = await ModelBench.running()
    var told: [String] = []
    bench.model.tell = { told.append($0) }
    let good = try text(bench)
    try good.replacing("\"window_ms\" : 350", with: "\"window_ms\" : 5000")
      .write(to: file(bench), atomically: true, encoding: .utf8)
    try await wait { bench.model.fileNotice != nil }
    bench.model.lookAgain()
    #expect(told.count == 1 && told[0].contains("trackpad.taps.window_ms"))
    try good.write(to: file(bench), atomically: true, encoding: .utf8)
    try await wait { bench.model.fileNotice == nil }
    bench.model.shutDown()
  }

  /// In the moment before macOS tells of the change by hand.
  @Test func aClickDoesNotWriteOverAChangeByHand() async throws {
    let bench = await ModelBench.running()
    try text(bench).replacing("new_tab", with: "refresh_page")
      .write(to: file(bench), atomically: true, encoding: .utf8)
    bench.model.change { $0.opensLinksInBackground = true }
    let after = try text(bench)
    #expect(
      after.contains("refresh_page")
        && !after.contains("\"up\" : {\n        \"action\" : \"new_tab\""))
    #expect(bench.saved?.opensLinksInBackground == true)
    bench.model.shutDown()
  }

  @Test func aFileThatIsGoneIsWrittenWithTheNextChange() async throws {
    let bench = await ModelBench.running()
    try FileManager.default.removeItem(at: file(bench))
    try await Task.sleep(for: .milliseconds(600))
    #expect(bench.model.panel.notices.isEmpty)
    #expect(bench.saved == nil)
    bench.model.change { $0.opensLinksInBackground = true }
    #expect(bench.saved == bench.model.settings.saved)
    bench.model.shutDown()
  }

  /// What the panel says must be true at the first start too: there were no
  /// settings before.
  @Test func aBrokenFileAfterAnUnreadableOneDoesNotClaimOlderSettings() async throws {
    let folder = TestFolder()
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    let file = folder.url.appending(path: "settings.json")
    try Data(#"{"version": 2}"#.utf8).write(to: file)
    let bench = ModelBench(testFolder: folder)
    await bench.model.start()
    try Data("{".utf8).write(to: file)
    bench.model.lookAgain()
    let text = try #require(bench.model.fileNotice?.text)
    #expect(text.contains("now it cannot be read"))
    #expect(text.contains("the settings that you see here count"))
    #expect(!text.contains("from before"))
    bench.model.shutDown()
  }

  // MARK: The trackpads

  enum Restart: CaseIterable, Sendable { case wake, silence, user, permission, notice }
  enum Arrival: CaseIterable, Sendable { case before, during, after }

  /// macOS tells of a second trackpad around a restart, but lists it only later.
  @Test(arguments: Restart.allCases, Arrival.allCases)
  func aTrackpadThatComesAroundARestartIsOpened(restart: Restart, arrival: Arrival) async {
    for lagsMs in [0.0, 300, 900, 2400] {
      let bench = await ModelBench.running()
      let touches = bench.touches
      var nowMs = 30_000.0
      let pass = { (ms: Double) in
        nowMs += ms
        bench.clock.advance(toMs: nowMs)
        bench.settle()
      }
      bench.touch(4, atMs: nowMs)
      let before = touches.timesStarted
      let arrive = { @Sendable () -> Void in touches.plug(2, isThere: true, late: lagsMs > 0) }
      if arrival == .before { arrive() }
      if arrival == .during { touches.duringTheNextStart(arrive) }
      switch restart {
      case .wake:
        bench.model.macFallsAsleep()
        bench.model.macWokeUp()
      case .silence: pass(1001)
      case .user:
        bench.model.setAway(true)
        bench.model.setAway(false)
      case .permission:
        for allows in [false, true] {
          bench.allow(allows)
          bench.model.lookAgain()
          bench.settle()
        }
      case .notice:
        touches.plug(1, isThere: true)
        bench.settle()
        pass(501)
      }
      bench.settle()
      if arrival == .after { arrive() }
      pass(lagsMs)
      touches.catchUp()
      pass(4000)
      #expect(touches.heard == [1, 2], "after \(lagsMs) ms")
      let starts = touches.timesStarted
      #expect(starts - before <= 2)
      pass(60_000)
      #expect(touches.timesStarted == starts, "and then no more")
      bench.swipeUp(atMs: nowMs + 8, on: 2)
      #expect(bench.finish() == newTab)
    }
  }

  // MARK: The rest

  /// It was refused for longer than the app goes on trying by itself.
  @Test func wakingUpTriesTheScrollGateAgain() async throws {
    let bench = await ModelBench.running()
    bench.scrolling.forbidOpening(true)
    bench.model.macFallsAsleep()
    bench.model.macWokeUp()
    bench.settle()
    bench.clock.advance(toMs: 60_000)
    bench.settle()
    #expect(!bench.scrolling.isOpen)
    bench.scrolling.forbidOpening(false)
    bench.model.macFallsAsleep()
    bench.model.macWokeUp()
    bench.settle()
    #expect(bench.scrolling.isOpen)
    bench.model.shutDown()
  }

  @Test func theLogTellsWhatHappenedAndNothingPrivate() async throws {
    let bench = await ModelBench.running()
    bench.swipeUp(atMs: 21_000)
    bench.model.macFallsAsleep()
    bench.model.macWokeUp()
    bench.model.setAway(true)
    bench.model.setAway(false)
    bench.allow(false)
    bench.model.lookAgain()
    try "{".write(to: file(bench), atomically: true, encoding: .utf8)
    bench.model.lookAgain()
    bench.touches.plug(isThere: false)
    bench.settle()
    _ = bench.finish()
    var left = bench.logLines[...]
    for line in [
      "Input Manager ", "the permission is there", "trackpad: on", "scrolling: goes",
      "swipe", "the Mac goes to sleep", "the Mac woke up", "another user", "the user is back",
      "the permission is missing", "settings file: damaged", "Input Manager ends",
    ] {
      let found = left.firstIndex { $0.contains(line) }
      #expect(found != nil, "\(line) in \(bench.logLines)")
      if let found { left = left[(found + 1)...] }
    }
    #expect(!bench.logLines.contains { $0.contains(bench.folder.lastPathComponent) })
  }
}
