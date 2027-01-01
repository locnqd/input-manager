import AppKit
import DeveloperKit
import Testing

@testable import InputManager

/// The Mac sleeps or changes its user in the middle of a swipe.
@MainActor struct SystemWatchTests {
  private func watched() async -> (ModelBench, SystemWatch, NotificationCenter) {
    let (bench, center) = (await ModelBench.running(), NotificationCenter())
    let watch = SystemWatch(model: bench.model, center: center)
    return (bench, watch, center)
  }
  private func beginSwipe(_ bench: ModelBench, atMs: Double) {
    for step in 0...6 { bench.touch(4, atMs: atMs + Double(step) * 8, up: Float(step) * 0.02) }
  }

  @Test func afterSleepAllRunsAgainWithoutAClick() async throws {
    let (bench, watch, center) = await watched()
    beginSwipe(bench, atMs: 21_000)
    #expect(!bench.fingersScroll)
    center.post(name: NSWorkspace.willSleepNotification, object: nil)
    #expect(!bench.scrolling.isOpen)
    // Before the Mac really sleeps, and while it wakes up.
    bench.swipeUp(atMs: 21_060)
    let before = bench.scrolling.timesOpened
    center.post(name: NSWorkspace.didWakeNotification, object: nil)
    for _ in 1...200 where bench.scrolling.timesOpened == before || !bench.scrolling.isOpen {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(bench.scrolling.timesOpened == before + 1, "a new tap, and only one")
    bench.lift(atMs: 21_200)
    bench.swipeUp(atMs: 23_000)
    #expect(bench.finish() == newTab)
    withExtendedLifetime(watch) {}
  }

  @Test func anotherUserHasAMacWithoutGestures() async {
    let (bench, watch, center) = await watched()
    beginSwipe(bench, atMs: 21_000)
    center.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    #expect(!bench.scrolling.isOpen)
    bench.swipeUp(atMs: 22_000)
    center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
    bench.settle()
    #expect(bench.scrolling.isOpen)
    bench.swipeUp(atMs: 24_000)
    #expect(bench.finish() == newTab)
    withExtendedLifetime(watch) {}
  }
}
