import Actions
import Carbon.HIToolbox
import DeveloperKit
import Foundation
import InputCore
import Synchronization
import Testing

@testable import unattended_run

private let digit = Input.key(Step.digit, isDown: true)
private let digitUp = Input.key(Step.digit, isDown: false)

struct GuardTests {
  @Test func nothingGoesOutWhileSomethingIsWrong() {
    let mac = StubDesktop()
    let desktop = GuardedDesktop(mac) { "the screen is locked" }
    desktop.post(digit)
    desktop.post(digitUp)
    #expect(mac.posted.isEmpty && desktop.pressed.isEmpty)
    #expect(desktop.stoppedBecause == "the screen is locked")
  }

  @Test func itLooksBeforeEachKeyAndNeverGoesOn() {
    let mac = StubDesktop()
    let obstacles = Mutex<[String?]>([nil, "TextEdit is not in front", nil, nil])
    let desktop = GuardedDesktop(mac) { obstacles.withLock { $0.removeFirst() } }
    for _ in 1...3 {
      desktop.post(digit)
      desktop.post(digitUp)
    }
    #expect(mac.posted == [digit, digitUp])
  }

  /// Otherwise it would stay down in whatever window is in front then.
  @Test func aKeyThatIsDownIsReleased() {
    let mac = StubDesktop()
    let obstacle = Mutex<String?>(nil)
    let desktop = GuardedDesktop(mac) { obstacle.withLock { $0 } }
    desktop.post(digit)
    obstacle.withLock { $0 = "the screen is locked" }
    desktop.post(digitUp)
    #expect(mac.posted == [digit, digitUp])
  }

  @Test func clicksLinksAndTheDockAreNeverLetThrough() {
    let mac = StubDesktop()
    let wishes: [(GuardedDesktop) -> Void] = [
      { $0.post(.mouse(.left, at: .zero, modifiers: [], isDown: true)) },
      { $0.notifyDock(.missionControl) },
      { $0.openInDefaultBrowser(URL(string: "https://example.com")!, inBackground: false) },
    ]
    for wish in wishes {
      let desktop = GuardedDesktop(mac) { nil }
      wish(desktop)
      desktop.post(digit)
      #expect(desktop.stoppedBecause != nil)
    }
    #expect(mac.posted.isEmpty)
  }

  /// The real look at the screen: this window does not exist anywhere.
  @Test func withoutTheTestWindowThereIsAnObstacle() {
    let obstacle = TestWindow(file: URL(filePath: "/nowhere")).obstacle()
    print("obstacle on this Mac: \(obstacle ?? "none")")
    #expect(obstacle != nil)
  }
}

struct TestWindowTests {
  /// Asking TextEdit takes a while.
  @Test func aScreenThatIsLockedMeanwhileIsNoticed() {
    var isLocked = false
    let obstacle = TestWindow.obstacle(
      on: { isLocked ? "the screen is locked" : nil },
      in: {
        isLocked = true
        return nil
      })
    #expect(obstacle == "the screen is locked")
  }

  @Test func textEditOnlyQuitsIfNothingElseIsOpen() {
    let window = TestWindow(file: URL(filePath: "/tmp/test.txt"))
    #expect(window.isOnlyTestFile([URL(filePath: "/tmp/test.txt")]))
    #expect(!window.isOnlyTestFile([URL(filePath: "/tmp/letter.txt")]))
    // A new document that was never saved.
    #expect(!window.isOnlyTestFile([nil]))
    #expect(!window.isOnlyTestFile([URL(filePath: "/tmp/test.txt"), nil]))
    #expect(!window.isOnlyTestFile([]))
  }

  @Test func onlyCommandSIsSave() {
    #expect(TestWindow.isSave(key: "S", modifiers: 0))
    // ⇧⌘S, such as "Duplicate", and an item without a shortcut.
    #expect(!TestWindow.isSave(key: "S", modifiers: 1))
    #expect(!TestWindow.isSave(key: "W", modifiers: 0))
    #expect(!TestWindow.isSave(key: nil, modifiers: nil))
  }
}

struct WholeWayTests {
  private static let touches = URL(filePath: #filePath)
    .deletingLastPathComponent()
    .appending(path: "../../Developer/UnattendedRun/touches.jsonl")

  /// From the records of a trackpad to the keys, in real time. Only the Mac at
  /// the end is a stub.
  @Test func theTouchesOfTheLiveRunPressTheRightKeys() async throws {
    let mac = StubDesktop()
    let run = try await UnattendedRun(
      Recording(Data(contentsOf: Self.touches)), on: mac, shortcuts: Step.shortcuts,
      settings: Step.settings, obstacle: { nil })
    for step in Step.all {
      _ = try await run.play(prompt: step.prompt)
      try await Task.sleep(for: .milliseconds(600))
    }
    run.end()

    let undo = Shortcut(CGKeyCode(kVK_ANSI_Z), .maskCommand)
    let selectAll = Shortcut(CGKeyCode(kVK_ANSI_A), .maskCommand)
    let copy = Shortcut(CGKeyCode(kVK_ANSI_C), .maskCommand)
    let paste = Shortcut(CGKeyCode(kVK_ANSI_V), .maskCommand)
    let expected = [
      Step.digit, undo, Step.digit, undo, Step.digit, selectAll, copy, paste, paste,
    ]
    #expect(
      mac.posted == expected.flatMap { [.key($0, isDown: true), .key($0, isDown: false)] })
  }

  @Test func theGuardHoldsBackTheWholeRun() async throws {
    let mac = StubDesktop()
    let run = try await UnattendedRun(
      Recording(Data(contentsOf: Self.touches)), on: mac, shortcuts: Step.shortcuts,
      settings: Step.settings, obstacle: { "TextEdit is not in front" })
    for prompt in 1...3 { _ = try await run.play(prompt: prompt) }
    run.end()
    #expect(mac.posted.isEmpty)
    #expect(run.desktop.stoppedBecause == "TextEdit is not in front")
  }
}

struct EndingTests {
  @Test func everythingIsPutRightOnceTheLastFirst() {
    let ending = Ending()
    let list = List()
    for number in 1...3 { ending.add { list.add(number) } }
    ending.run()
    ending.run()
    #expect(list.all == [3, 2, 1])
  }

  private final class List: Sendable {
    private let numbers = Mutex<[Int]>([])
    var all: [Int] { numbers.withLock { $0 } }
    func add(_ number: Int) { numbers.withLock { $0.append(number) } }
  }
}

private final class StubDesktop: Desktop {
  private struct NoClipboard: Clipboard {
    let isReadable = true
    let changeCount = 0
    let text: String? = nil
    let isEmpty = true
    func contents() -> ClipboardContents? { ClipboardContents() }
    func replace(with _: ClipboardContents) {}
  }

  private let inputs = Mutex<[Input]>([])
  var posted: [Input] { inputs.withLock { $0 } }

  let clipboard: any Clipboard = NoClipboard()
  let pointer = CGPoint.zero
  var nowMs: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }
  func isSameAppInFront(asAtMs ms: Double) -> Bool { true }
  func sleep(ms: Double) { Thread.sleep(forTimeInterval: ms / 1000) }
  func post(_ input: Input) { inputs.withLock { $0.append(input) } }
  func notifyDock(_: DockMessage) {}
  func openInDefaultBrowser(_: URL, inBackground _: Bool) {}
  func open(_: URL, in _: FrontApp, failed _: @escaping @Sendable () -> Void) {}
  func frontApp(at _: CGPoint) -> FrontApp? { nil }
  func link(at _: CGPoint, in _: FrontApp, while _: () -> Bool) -> Link? { nil }
}
