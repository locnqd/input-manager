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
      let real = bench.folder.appendingPathExtension("real")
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
