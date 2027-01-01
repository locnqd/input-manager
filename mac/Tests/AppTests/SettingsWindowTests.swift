import AppKit
import Foundation
import Testing

@testable import InputManager

/// The window is never shown here, so nothing comes to the front.
@MainActor struct SettingsWindowTests {
  private func wait(for isTrue: () -> Bool) async throws {
    for _ in 1...500 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(isTrue())
  }

  @Test func itGoesWhenItClosesAndComesBackAsItWas() async throws {
    let bench = await ModelBench.running()
    let settings = SettingsWindow(model: bench.model, file: bench.folder) {}
    let frame = NSRect(x: 60, y: 70, width: 800, height: 640)
    weak var first: NSWindow?
    autoreleasepool {
      let window = settings.bringBack()
      #expect(settings.bringBack() === window)
      first = window
      window.setFrame(frame, display: false)
      settings.place.page = "mouse"
      window.close()
    }
    try await wait { first == nil }
    let second = settings.bringBack()
    #expect(second.frame == frame)
    second.layoutIfNeeded()
    try await wait { second.title == "Mouse" }
    second.close()
    bench.model.shutDown()
  }

  /// The user clicks "Run in 2 Seconds", closes the window and goes elsewhere.
  @Test func anActionOnTrialRunsOnceAlsoIfTheWindowCloses() async throws {
    let bench = await ModelBench.running()
    let settings = SettingsWindow(model: bench.model, file: bench.folder) {}
    let window = settings.bringBack()
    bench.model.tryAction(.newTab, afterS: 0.05)
    window.close()
    try await wait { bench.model.actionOnTrial == nil }
    _ = settings.bringBack()
    #expect(bench.finish() == newTab)
  }
}
