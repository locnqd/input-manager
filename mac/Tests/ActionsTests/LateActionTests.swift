import Foundation
import InputCore
import Testing

@testable import Actions

private let gesture = Gesture.tap(fingers: 4, count: 1)

/// What was held up must not come out later, when another window may be in
/// front.
struct LateActionTests {
  private let mail = FrontApp(processID: 1, bundleURL: nil, isBrowser: false, isChromium: false)
  private let link = Link(url: URL(string: "https://example.com/a"))
  /// What the search does before it looks for a link.
  private let search = ["0 cmd 8 down", "15 cmd 8 up"]

  @Test func anActionBehindASlowLinkIsDropped() {
    let desktop = FakeDesktop(app: mail, link: link)
    desktop.linkTakesMs = 2000
    let queue = ActionQueue(desktop: desktop)
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.run(.closeTab, for: gesture, dueAtMs: 500)
    queue.settle()
    // The link itself comes too late as well.
    #expect(desktop.log == search)
  }

  @Test func anActionBehindASlowClipboardIsDropped() {
    let desktop = FakeDesktop(copies: ("word", afterMs: 5))
    desktop.fakeClipboard.readingTakesMs = 2000
    let queue = ActionQueue(desktop: desktop)
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.run(.closeTab, for: gesture, dueAtMs: 500)
    queue.settle()
    #expect(desktop.log.isEmpty)
  }

  @Test func theLimitIsOneSecondFromTheGesture() {
    let desktop = FakeDesktop()
    desktop.sleep(ms: 5000)
    let queue = ActionQueue(desktop: desktop)
    queue.run(.closeTab, for: gesture, dueAtMs: 3999)
    queue.settle()
    #expect(desktop.log.isEmpty)
    queue.run(.closeTab, for: gesture, dueAtMs: 4000)
    queue.settle()
    #expect(desktop.log.count == 2)
  }

  /// The longest wait in ordinary use.
  @Test func anActionBehindTwoSearchesStillRuns() {
    let desktop = FakeDesktop(app: mail, link: link)
    desktop.linkTakesMs = 200
    let queue = ActionQueue(desktop: desktop)
    for action in [Action.searchGoogle, .searchGoogle, .closeTab] {
      queue.run(action, for: gesture, dueAtMs: 0)
    }
    queue.settle()
    #expect(desktop.log.suffix(2) == ["790 cmd 13 down", "805 cmd 13 up"])
  }

  @Test(arguments: ["dropped", "closed"])
  func whatWaitsIsGoneOnceItIsSwitchedOff(how: String) {
    let desktop = FakeDesktop(app: mail, link: link)
    let queue = ActionQueue(desktop: desktop)
    desktop.linkTakesMs = 50
    desktop.afterLink = {
      if how == "dropped" { queue.dropWaiting() } else { queue.setOpen(false) }
    }
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.run(.closeTab, for: gesture, dueAtMs: 0)
    queue.settle()
    #expect(desktop.log == search)

    // Switched on again, only what is new runs.
    queue.setOpen(true)
    queue.run(.paste, for: gesture, dueAtMs: desktop.nowMs)
    queue.settle()
    #expect(desktop.log.count == search.count + 2)
  }

  @Test func aClosedQueueTakesNothing() {
    let desktop = FakeDesktop()
    let queue = ActionQueue(desktop: desktop)
    queue.setOpen(false)
    queue.run(.closeTab, for: gesture, dueAtMs: 0)
    queue.setOpen(true)
    queue.settle()
    #expect(desktop.log.isEmpty)
  }

  @Test func aLinkOfAWindowThatIsGoneIsNotOpened() {
    let desktop = FakeDesktop(app: mail, link: link)
    desktop.linkTakesMs = 100
    desktop.leavesAtMs = 250
    let queue = ActionQueue(desktop: desktop)
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.settle()
    #expect(desktop.log == search)
  }
}

/// The browser may be busy for seconds before it refuses a link.
struct RefusedLinkTests {
  @Test(arguments: [(400.0, 5), (2000.0, 3)])
  func theClickInsteadOfItIsNotLateEither(refusingTakesMs: Double, inputs: Int) {
    let browser = FrontApp(processID: 1, bundleURL: nil, isBrowser: true, isChromium: false)
    let link = Link(url: URL(string: "https://example.com/a"))
    let desktop = FakeDesktop(app: browser, link: link, opensLinks: false)
    desktop.refusingTakesMs = refusingTakesMs
    let queue = ActionQueue(desktop: desktop)
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.settle()
    queue.settle()
    // The search, the link, and then the click or nothing.
    #expect(desktop.log.count == inputs)
  }
}

struct LinkFinderTests {
  @Test func everyQuestionToAnAppHasALimit() {
    #expect(AnswerLimit.isSet)
  }

  @Test func aLinkDeepInAWindowIsFound() {
    #expect(finder(isWanted: { true }).link(at: .zero)?.url == Element.address)
  }

  /// Each answer can take 0.2 seconds, and there may be thousands.
  @Test func itStopsAskingWhenNobodyWantsTheAnswer() {
    let asked = Counter()
    let finder = finder(asked: asked, isWanted: { asked.count < 5 })
    #expect(finder.link(at: .zero) == nil)
    #expect(asked.count < 10)
  }

  private func finder(
    asked: Counter = Counter(), isWanted: @escaping () -> Bool
  ) -> LinkFinder<Element> {
    let app = Element(depth: 0, asked: asked)
    return LinkFinder(
      processID: 1, isBrowser: true, isChromium: false, app: app, wholeScreen: app,
      isWanted: isWanted)
  }

  private final class Counter { var count = 0 }

  /// A row of groups, one in the other, with a link in the last.
  private struct Element: ScreenElement {
    static let address = URL(string: "https://example.com/deep")
    let depth: Int
    let asked: Counter

    var role: String {
      asked.count += 1
      return depth == 20 ? "AXLink" : "AXGroup"
    }
    var url: URL? { Self.address }
    var frame: CGRect? { nil }
    var parent: Self? { nil }
    var children: [Self] { depth < 20 ? [Self(depth: depth + 1, asked: asked)] : [] }
    var processID: pid_t? { 1 }
    func hit(at _: CGPoint) -> Self? { nil }
    func turnOn(_: String) {}
  }
}

struct BringBackTests {
  /// The browser may take seconds to start.
  @Test func anAppThatTheUserWentToStaysInFront() {
    #expect(MacDesktop.bringsBack(1, browser: 2, inFrontNow: 2))
    #expect(MacDesktop.bringsBack(1, browser: 2, inFrontNow: 1))
    #expect(!MacDesktop.bringsBack(1, browser: 2, inFrontNow: 3))
  }
}
