import AppKit
import Testing

@testable import InputManager

/// They show the panel and the settings window for a moment and take the
/// keyboard, so they only run if asked. No key is sent to another app.
@MainActor
@Suite(
  .serialized, .enabled(if: ProcessInfo.processInfo.environment["SHOWS_PANEL"] != nil))
struct StatusIconTests {
  private let application = NSApplication.shared
  private var isInFront: Bool { NSWorkspace.shared.frontmostApplication == .current }

  /// `swift test` does not run the app, so it would not hear what macOS says.
  private func whileTheAppRuns(_ body: @escaping @MainActor () async throws -> Void) async {
    _ = application.setActivationPolicy(.accessory)
    await withCheckedContinuation { done in
      // Not from a task: the tasks of the main actor would wait for its end.
      RunLoop.main.perform { [application] in
        MainActor.assumeIsolated {
          Task {
            do { try await body() } catch { Issue.record(error) }
            application.stop(nil)
            // It only stops after an event.
            NSEvent.otherEvent(
              with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
              windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0
            ).map { application.postEvent($0, atStart: false) }
          }
          application.run()
        }
        done.resume()
      }
    }
  }

  private func listen(forS seconds: Double) async throws {
    try await Task.sleep(for: .seconds(seconds))
  }

  private func wait(for isTrue: () -> Bool) async throws {
    for _ in 1...300 where !isTrue() { try await listen(forS: 0.01) }
    #expect(isTrue())
  }

  private func window(of icon: StatusIcon) throws -> NSWindow {
    try #require(icon.panel.contentViewController?.view.window)
  }

  /// Handed to this app itself.
  private func press(_ key: String, code: UInt16) throws {
    application.sendEvent(
      try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
          windowNumber: application.keyWindow?.windowNumber ?? 0, context: nil, characters: key,
          charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)))
  }

  /// At the start of the app the icon has no place yet.
  @Test func aPanelThatOpensByItselfTakesNoKeys() async {
    await whileTheAppRuns {
      let bench = await ModelBench.running()
      let icon = StatusIcon(model: bench.model)
      icon.openByItself()
      try await wait { icon.panel.isShown }
      try await listen(forS: 0.5)
      #expect(icon.panel.isShown && !icon.keys.reachThePanel)
      #expect(!application.isActive && !isInFront)
      let quiet = try window(of: icon).frame
      icon.closePanel()
      try await wait { !icon.panel.isShown }

      icon.clicked()
      try await wait { icon.keys.reachThePanel }
      let asked = try window(of: icon).frame
      #expect(asked == quiet, "both are at the same place")
      icon.clicked()
      try await wait { !icon.panel.isShown }
      bench.model.shutDown()
    }
  }

  @Test func aClickGivesThePanelTheKeysAndLeavesTheOtherAppInFront() async {
    await whileTheAppRuns {
      let bench = await ModelBench.running()
      let icon = StatusIcon(model: bench.model)
      try await listen(forS: 0.5)
      icon.clicked()
      try await wait { icon.keys.reachThePanel }
      try await listen(forS: 0.3)
      #expect(icon.keys.reachThePanel && !isInFront)
      try press("\u{1b}", code: 53)
      try await wait { !icon.panel.isShown }
      #expect(!icon.keys.reachThePanel && !application.isActive && !isInFront)
      bench.model.shutDown()
    }
  }

  @Test func theSettingsWindowComesToTheFrontWithTheKeys() async {
    await whileTheAppRuns {
      let bench = await ModelBench.running()
      let icon = StatusIcon(model: bench.model)
      let settings = SettingsWindow(model: bench.model, file: bench.folder) {}
      try await listen(forS: 0.5)
      icon.clicked()
      try await wait { icon.keys.reachThePanel }
      icon.closePanel()
      settings.open()
      try await wait { !icon.panel.isShown }
      try await listen(forS: 0.3)
      #expect(isInFront && settings.bringBack().isKeyWindow)
      settings.bringBack().close()
      application.hide(nil)
      try await wait { !isInFront }
      application.unhideWithoutActivation()
      bench.model.shutDown()
    }
  }
}
