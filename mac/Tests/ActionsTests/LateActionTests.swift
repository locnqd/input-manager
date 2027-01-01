import Foundation
import InputCore
import Synchronization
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
    let bothWait = DispatchSemaphore(value: 0)
    desktop.afterLink = {
      bothWait.wait()
      if how == "dropped" { queue.dropWaiting() } else { queue.setOpen(false) }
    }
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.run(.closeTab, for: gesture, dueAtMs: 0)
    bothWait.signal()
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

/// Within the second too, the user can go to another app.
struct OtherAppTests {
  private let mail = FrontApp(processID: 1, bundleURL: nil, isBrowser: false, isChromium: false)
  private let link = Link(url: URL(string: "https://example.com/a"))
  private let search = ["0 cmd 8 down", "15 cmd 8 up"]

  /// The search ends at 700. The user left at 600.
  @Test(arguments: [
    (Action.closeTab, 0), (.customShortcut, 0), (.middleClick, 0), (.searchGoogle, 0),
    (.appExpose, 0),
    // They look the same everywhere.
    (.missionControl, 1), (.launchpad, 1), (.spotlight, 2),
  ])
  func anActionForTheAppBeforeIsDropped(action: Action, inputs: Int) {
    let desktop = FakeDesktop(app: mail, link: link)
    desktop.linkTakesMs = 505
    desktop.leavesAtMs = 600
    var settings = ActionSettings()
    settings.customShortcuts[gesture] = .copy
    let queue = ActionQueue(desktop: desktop, settings: settings)
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.run(action, for: gesture, dueAtMs: 300)
    queue.settle()
    #expect(desktop.nowMs >= 700)
    #expect(desktop.log.count == search.count + inputs)
  }

  /// Such as in the browser that the search has opened.
  @Test func aGestureInTheNewAppCounts() {
    let desktop = FakeDesktop()
    desktop.leavesAtMs = 600
    desktop.sleep(ms: 700)
    let queue = ActionQueue(desktop: desktop)
    queue.run(.closeTab, for: gesture, dueAtMs: 650)
    queue.settle()
    #expect(desktop.log.count == 2)
  }

  /// If the Host was held up, the gesture is older than the call.
  @Test func whatCountsIsTheTimeOfTheGesture() {
    let desktop = FakeDesktop()
    desktop.leavesAtMs = 600
    desktop.sleep(ms: 700)
    let queue = ActionQueue(desktop: desktop)
    queue.run(.closeTab, for: gesture, dueAtMs: 500)
    queue.settle()
    #expect(desktop.log.isEmpty)
  }

  @Test func aSearchCopiesNothingInTheNextApp() {
    let desktop = FakeDesktop(copies: ("word", afterMs: 5))
    desktop.fakeClipboard.readingTakesMs = 300
    desktop.leavesAtMs = 200
    let queue = ActionQueue(desktop: desktop)
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.settle()
    #expect(desktop.log.isEmpty)
  }

  /// The search is over, but the clipboard still comes back.
  @Test func whoLeavesWhileTheAppCopiesGetsTheClipboardBack() {
    let desktop = FakeDesktop(copies: ("word", afterMs: 100))
    let before = FakeClipboard.contents("mine")
    desktop.fakeClipboard.replace(with: before)
    desktop.leavesAtMs = 50
    let queue = ActionQueue(desktop: desktop)
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.settle()
    #expect(desktop.log == search)
    #expect(desktop.fakeClipboard.contents() == before)
  }

  /// A browser that opens a link in the background is in front for a moment.
  @Test func whoIsBackInTimeGetsTheAction() {
    let desktop = FakeDesktop(app: mail, link: link)
    desktop.linkTakesMs = 505
    let queue = ActionQueue(desktop: desktop)
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.settle()
    // The link is open at 700. The next gesture came before.
    #expect(desktop.nowMs == 700)
    (desktop.leavesAtMs, desktop.isBackAtMs) = (650, 690)
    queue.run(.closeTab, for: gesture, dueAtMs: 600)
    queue.settle()
    #expect(desktop.log.suffix(2) == ["700 cmd 13 down", "715 cmd 13 up"])
  }

  /// Nobody knows which of the two windows it was meant for.
  @Test func aGestureInTheAppInBetweenIsDropped() {
    let desktop = FakeDesktop()
    (desktop.leavesAtMs, desktop.isBackAtMs) = (650, 690)
    desktop.sleep(ms: 700)
    let queue = ActionQueue(desktop: desktop)
    queue.run(.closeTab, for: gesture, dueAtMs: 660)
    queue.settle()
    #expect(desktop.log.isEmpty)
  }

  @Test func itIsKnownWhichAppWasInFront() {
    let app = Mutex<pid_t?>(1)
    let nowMs = Mutex(0.0)
    let watch = FrontAppWatch(
      look: { app.withLock { $0 } }, nowMs: { nowMs.withLock { $0 } })
    func go(to next: pid_t?, atMs ms: Double) {
      app.withLock { $0 = next }
      nowMs.withLock { $0 = ms }
      watch.lookAgain()
    }
    #expect(watch.isSameApp(asAtMs: -5))
    go(to: 2, atMs: 1000)
    #expect(!watch.isSameApp(asAtMs: 999))
    #expect(watch.isSameApp(asAtMs: 1000))
    go(to: 1, atMs: 2000)
    #expect(watch.isSameApp(asAtMs: 999))
    #expect(!watch.isSameApp(asAtMs: 1999))
    #expect(watch.isSameApp(asAtMs: 2000))

    // What is long ago is forgotten, and then nothing is the same.
    for change in 0..<200 { go(to: pid_t(change % 2 + 1), atMs: 3000 + Double(change)) }
    #expect(!watch.isSameApp(asAtMs: 0))
    #expect(watch.isSameApp(asAtMs: 3199))
  }
}

/// Nobody sees why a search did nothing, so it has to say so.
struct SearchHeldUpTests {
  private let mail = FrontApp(processID: 1, bundleURL: nil, isBrowser: false, isChromium: false)
  private let link = Link(url: URL(string: "https://example.com/a"))

  enum HeldUp: CaseIterable { case byLink, byClipboard, byActionBefore, byRefusal }

  @Test(arguments: HeldUp.allCases)
  func itSaysThatItTookTooLong(heldUp: HeldUp) {
    var app = mail
    app.isBrowser = heldUp == .byRefusal
    let desktop = FakeDesktop(app: app, link: link, opensLinks: heldUp != .byRefusal)
    var dueAtMs = 0.0
    switch heldUp {
    case .byLink: desktop.linkTakesMs = 2000
    case .byClipboard: desktop.fakeClipboard.readingTakesMs = 2000
    case .byActionBefore: dueAtMs = -1001
    case .byRefusal: desktop.refusingTakesMs = 2000
    }
    let problems = problems(on: desktop) { $0.run(.searchGoogle, for: gesture, dueAtMs: dueAtMs) }
    #expect(problems.last == .tookTooLong)
  }

  /// Whoever switched it off or went away knows why. An earlier hint stays.
  @Test func otherwiseItSaysNothing() {
    let desktop = FakeDesktop(app: mail, link: link)
    desktop.linkTakesMs = 100
    desktop.leavesAtMs = 250
    #expect(problems(on: desktop) { $0.run(.searchGoogle, for: gesture, dueAtMs: 0) }.isEmpty)

    let other = FakeDesktop(app: mail, link: link)
    let switchedOff = problems(on: other) { queue in
      other.afterLink = { queue.dropWaiting() }
      queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    }
    #expect(switchedOff.isEmpty)
  }

  private func problems(
    on desktop: FakeDesktop, _ act: (ActionQueue) -> Void
  ) -> [SearchProblem?] {
    let heard = Mutex<[SearchProblem?]>([])
    let queue = ActionQueue(
      desktop: desktop, searchEnded: { problem in heard.withLock { $0.append(problem) } })
    act(queue)
    queue.settle()
    queue.settle()
    return heard.withLock { $0 }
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

/// Before a link opens, macOS is asked which window gets the click.
struct SlowLookTests {
  /// The search, the link that is refused, and then nothing.
  @Test(arguments: [([0, 2000.0], true, 2), ([0, 0, 2000], false, 3)])
  func nothingIsClickedOrOpenedAfterIt(looksTakeMs: [Double], opensLinks: Bool, inputs: Int) {
    let browser = FrontApp(processID: 1, bundleURL: nil, isBrowser: true, isChromium: false)
    let link = Link(url: URL(string: "https://example.com/a"))
    let desktop = FakeDesktop(app: browser, link: link, opensLinks: opensLinks)
    desktop.looksTakeMs = looksTakeMs
    let problem = Mutex<SearchProblem?>(nil)
    let queue = ActionQueue(
      desktop: desktop, searchEnded: { ended in problem.withLock { $0 = ended } })
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.settle()
    queue.settle()
    #expect(desktop.log.count == inputs)
    #expect(problem.withLock { $0 } == .tookTooLong)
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
