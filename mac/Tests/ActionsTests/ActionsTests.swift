import AppKit
import Carbon.HIToolbox
import InputCore
import Synchronization
import Testing

@testable import Actions

private let gesture = Gesture.tap(fingers: 4, count: 1)

/// Runs actions one after the other, and returns what reached the desktop.
private func run(
  _ actions: Action..., on desktop: FakeDesktop = FakeDesktop(),
  settings: ActionSettings = ActionSettings()
) -> [String] {
  let queue = ActionQueue(desktop: desktop, settings: settings)
  for action in actions { queue.run(action, for: gesture, dueAtMs: desktop.nowMs) }
  queue.settle()
  // A click for a link that was refused is an action of its own.
  queue.settle()
  return desktop.log
}

struct KeyAndClickTests {
  @Test(arguments: [
    (Action.closeTab, "cmd \(kVK_ANSI_W)"), (.newTab, "cmd \(kVK_ANSI_T)"),
    (.reopenTab, "cmd shift \(kVK_ANSI_T)"), (.refreshPage, "cmd \(kVK_ANSI_R)"),
    (.copy, "cmd \(kVK_ANSI_C)"), (.paste, "cmd \(kVK_ANSI_V)"),
    (.undo, "cmd \(kVK_ANSI_Z)"), (.spotlight, "cmd \(kVK_Space)"),
  ])
  func keysAreHeldFor15Ms(action: Action, key: String) {
    #expect(run(action) == ["0 \(key) down", "15 \(key) up"])
  }

  /// With whatever keys the user holds down, as in 4.5.3.
  @Test func clicksGoToThePointer() {
    #expect(run(.middleClick) == ["0 held middle down at 10,20", "15 held middle up at 10,20"])
    #expect(run(.rightClick) == ["0 held right down at 10,20", "15 held right up at 10,20"])
  }

  @Test func theDockShowsItsViews() {
    #expect(
      run(.missionControl, .appExpose, .launchpad)
        == ["0 dock missionControl", "0 dock appExpose", "0 dock launchpad"])
  }

  @Test func eachGestureHasItsOwnShortcut() {
    var settings = ActionSettings()
    settings.customShortcuts[gesture] = Shortcut(kVK_ANSI_5, .maskShift)
    #expect(run(.customShortcut, settings: settings) == ["0 shift 23 down", "15 shift 23 up"])
    settings.customShortcuts = [.tap(fingers: 5, count: 1): Shortcut(kVK_ANSI_5, [])]
    #expect(run(.customShortcut, settings: settings) == [])
  }

  @Test func noActionDoesNothing() {
    #expect(run(.none) == [])
  }

  @Test func twoActionsNeverMix() {
    #expect(
      run(.undo, .paste) == ["0 cmd 6 down", "15 cmd 6 up", "15 cmd 9 down", "30 cmd 9 up"])
  }

  @Test func anActionWaitsForASearchToEnd() {
    let desktop = FakeDesktop(copies: ("word", afterMs: 50))
    #expect(
      run(.searchGoogle, .paste, on: desktop) == [
        "0 cmd 8 down", "15 cmd 8 up", "50 open https://www.google.com/search?q=word",
        "50 cmd 9 down", "65 cmd 9 up",
      ])
  }
}

/// The clipboard is borrowed for a search. What was on it comes back.
struct SearchTests {
  private let before = ClipboardContents(items: [
    [
      .init(type: "public.utf8-plain-text", data: Data("mine".utf8)),
      .init(type: "public.rtf", data: Data([1, 2, 3])),
    ],
    [.init(type: "public.png", data: Data([4]))],
  ])

  @Test func theClipboardComesBackInEveryForm() {
    let desktop = FakeDesktop(copies: ("  two words\n", afterMs: 50))
    desktop.fakeClipboard.replace(with: before)
    #expect(
      run(.searchGoogle, on: desktop).last
        == "50 open https://www.google.com/search?q=two%20words")
    #expect(desktop.fakeClipboard.contents() == before)
  }

  @Test func anEmptyClipboardIsEmptyAgain() {
    let desktop = FakeDesktop(copies: ("word", afterMs: 5))
    _ = run(.searchGoogle, on: desktop)
    #expect(desktop.fakeClipboard.isEmpty)
  }

  @Test func ifNothingIsCopiedTheClipboardIsNotTouched() {
    let desktop = FakeDesktop()
    desktop.fakeClipboard.replace(with: before)
    let count = desktop.fakeClipboard.changeCount
    #expect(run(.searchGoogle, on: desktop) == ["0 cmd 8 down", "15 cmd 8 up"])
    #expect(desktop.fakeClipboard.changeCount == count)
    #expect(desktop.nowMs == 195)
  }

  /// Known: the app cannot tell whose copy it is by then.
  @Test func aCopyThatComesTooLateStays() {
    let desktop = FakeDesktop(copies: ("late", afterMs: 230))
    desktop.fakeClipboard.replace(with: before)
    #expect(run(.searchGoogle, on: desktop).count == 2)
    desktop.sleep(ms: 100)
    #expect(desktop.fakeClipboard.text == "late")
  }

  @Test func whatTheUserCopiesMeanwhileWins() {
    let desktop = FakeDesktop(copies: ("word", afterMs: 50))
    desktop.fakeClipboard.replace(with: before)
    desktop.fakeClipboard.userCopiesWhileItIsRead("newer")
    #expect(run(.searchGoogle, on: desktop).last?.hasSuffix("q=word") == true)
    #expect(desktop.fakeClipboard.text == "newer")
  }

  @Test func onlySpacesAreNoSelection() {
    let desktop = FakeDesktop(copies: (" \n", afterMs: 5))
    desktop.fakeClipboard.replace(with: before)
    #expect(run(.searchGoogle, on: desktop).count == 2)
    #expect(desktop.fakeClipboard.contents() == before)
  }

  /// As in 4.5.3, which leaves a plus sign as it is: quirk 12.
  @Test func aPlusSignIsSentAsItIs() {
    let desktop = FakeDesktop(copies: ("C++", afterMs: 5))
    #expect(run(.searchGoogle, on: desktop).last == "15 open https://www.google.com/search?q=C++")
  }

  @Test func aClipboardThatMayNotBeReadIsLeftAlone() {
    let desktop = FakeDesktop(app: mail, link: link, copies: ("word", afterMs: 5))
    desktop.fakeClipboard.replace(with: before)
    desktop.fakeClipboard.isReadable = false
    expectNothingTried(on: desktop, because: .clipboardNotAllowed)
  }

  @Test func aClipboardThatCannotBeSavedIsLeftAlone() {
    let desktop = FakeDesktop(app: mail, link: link, copies: ("word", afterMs: 5))
    desktop.fakeClipboard.replace(with: before)
    desktop.fakeClipboard.isComplete = false
    expectNothingTried(on: desktop, because: .clipboardNotComplete)
  }

  private let mail = FrontApp(processID: 1, bundleURL: nil, isBrowser: false, isChromium: false)
  private let link = Link(url: URL(string: "https://example.com/a"))

  private func expectNothingTried(on desktop: FakeDesktop, because expected: SearchProblem) {
    let problems = Mutex<[SearchProblem?]>([])
    let count = desktop.fakeClipboard.changeCount
    let queue = ActionQueue(
      desktop: desktop, searchEnded: { problem in problems.withLock { $0.append(problem) } })
    queue.run(.searchGoogle, for: gesture, dueAtMs: 0)
    queue.settle()
    #expect(desktop.log.isEmpty)
    #expect(desktop.fakeClipboard.changeCount == count)
    #expect(problems.withLock { $0 } == [expected])

    // As soon as it works again, there is no problem any more.
    desktop.fakeClipboard.isReadable = true
    desktop.fakeClipboard.isComplete = true
    queue.run(.searchGoogle, for: gesture, dueAtMs: desktop.nowMs)
    queue.settle()
    #expect(problems.withLock { $0.last } == .some(nil))
    #expect(desktop.log.count == 3)
    #expect(desktop.fakeClipboard.contents() == before)
  }

  /// `finish` is what the app calls before it quits.
  @Test func quittingWaitsUntilTheClipboardIsBack() {
    let desktop = SlowDesktop()
    desktop.fake.fakeClipboard.replace(with: before)
    let queue = ActionQueue(desktop: desktop)
    queue.run(.searchGoogle, for: gesture, dueAtMs: desktop.nowMs)
    while desktop.fake.log.isEmpty { Thread.sleep(forTimeInterval: 0.001) }
    queue.run(.paste, for: gesture, dueAtMs: desktop.nowMs)
    queue.finish()
    #expect(desktop.fake.fakeClipboard.contents() == before)
    #expect(desktop.fake.log.count == 3)
  }
}

struct ChangedSettingsTests {
  /// Something slow is under way while the user changes a shortcut.
  @Test func whatWaitsIsDroppedAndTheNextActionFollowsTheNewSettings() {
    let desktop = SlowDesktop()
    var settings = ActionSettings()
    settings.customShortcuts[gesture] = Shortcut(kVK_ANSI_1, [])
    let queue = ActionQueue(desktop: desktop, settings: settings)
    queue.run(.undo, for: gesture, dueAtMs: desktop.nowMs)
    while desktop.fake.log.isEmpty { Thread.sleep(forTimeInterval: 0.001) }
    queue.run(.customShortcut, for: gesture, dueAtMs: desktop.nowMs)
    settings.customShortcuts[gesture] = Shortcut(kVK_ANSI_2, [])
    queue.change(to: settings)
    queue.settle()
    #expect(desktop.fake.log.count == 2, "only the key that was begun")

    queue.run(.customShortcut, for: gesture, dueAtMs: desktop.nowMs)
    queue.settle()
    #expect(desktop.fake.log.dropFirst(2).allSatisfy { $0.contains(" \(kVK_ANSI_2) ") })
    #expect(desktop.fake.log.count == 4)
  }
}

struct LinkTests {
  private let address = URL(string: "https://example.com/a")!
  private let browser = FrontApp(processID: 1, bundleURL: nil, isBrowser: true, isChromium: false)
  private let mail = FrontApp(processID: 1, bundleURL: nil, isBrowser: false, isChromium: false)

  /// Without the keys of the search before it.
  private func open(
    _ url: URL?, in app: FrontApp?, inBackground: Bool = false, opensLinks: Bool = true
  ) -> [String] {
    var settings = ActionSettings()
    settings.opensLinksInBackground = inBackground
    let desktop = FakeDesktop(app: app, link: Link(url: url), opensLinks: opensLinks)
    return Array(run(.searchGoogle, on: desktop, settings: settings).dropFirst(2))
  }

  @Test func aBrowserOpensItsOwnLink() {
    #expect(open(address, in: browser) == ["195 open https://example.com/a in the app"])
  }

  @Test func inTheBackgroundABrowserIsClicked() {
    #expect(
      open(address, in: browser, inBackground: true)
        == ["195 cmd left down at 10,20", "210 cmd left up at 10,20"])
  }

  @Test func otherAppsUseTheDefaultBrowser() {
    #expect(open(address, in: mail) == ["195 open https://example.com/a"])
    #expect(
      open(address, in: mail, inBackground: true)
        == ["195 open https://example.com/a in background"])
  }

  @Test func withoutAnAddressTheLinkIsClicked() {
    #expect(
      open(nil, in: mail)
        == ["195 cmd shift left down at 10,20", "210 cmd shift left up at 10,20"])
  }

  @Test func aBrowserThatRefusesIsClicked() {
    #expect(open(address, in: browser, opensLinks: false).count == 3)
  }

  @Test(arguments: ["mailto:somebody@example.com", "file:///etc/hosts", "https://"])
  func onlyWebAddressesAreOpened(text: String) {
    #expect(open(URL(string: text), in: mail) == [])
  }

  @Test func anotherWindowOverThePointerPreventsIt() {
    #expect(open(address, in: nil) == [])
  }

  @Test(arguments: [
    ("com.google.Chrome", "Google Chrome", (isBrowser: true, isChromium: true)),
    ("com.brave.Browser.beta", "Brave Browser Beta", (true, true)),
    ("com.apple.Safari", "Safari", (true, false)),
    ("org.example.fork", "Firefox Fork", (true, false)),
    ("org.example.research", "Research", (false, false)),
    // Web pages installed as apps: 4.5.3 opens their links in the default
    // browser.
    ("com.google.Chrome.app.abcdef", "Gmail", (false, true)),
    ("com.microsoft.edgemac.app.abcdef", "Notes", (false, true)),
  ])
  func browsersAreKnown(id: String, name: String, kind: (isBrowser: Bool, isChromium: Bool)) {
    let app = FrontApp(processID: 1, bundleURL: nil, bundleID: id, name: name)
    #expect(app.isBrowser == kind.isBrowser)
    #expect(app.isChromium == kind.isChromium)
  }
}

struct SettingsForTheCoreTests {
  @Test func aGestureWithoutItsShortcutReachesTheCoreAsNone() {
    var settings = GestureCore.defaultSettings
    let custom = Action.customShortcut
    settings.three_finger_taps = TapGroup(
      enabled: true, once: custom, twice: custom, three_times: custom)
    settings.four_finger_taps = TapGroup(
      enabled: true, once: .copy, twice: custom, three_times: .none)
    settings.four_finger_swipes = SwipeGroup(enabled: true, up: custom, down: custom)
    var choices = ActionSettings()
    choices.customShortcuts = [
      .tap(fingers: 3, count: 2): .copy, .swipe(fingers: 4, isUp: false): .copy,
    ]

    let result = choices.forCore(settings)
    #expect(result.three_finger_taps.once == .none)
    #expect(result.three_finger_taps.twice == custom)
    #expect(result.three_finger_taps.three_times == .none)
    #expect(result.four_finger_taps.once == .copy)
    #expect(result.four_finger_taps.twice == .none)
    #expect(result.four_finger_swipes.up == .none)
    #expect(result.four_finger_swipes.down == custom)
  }

  /// The reason for it: the first tap has nothing to wait for.
  @Test func soTheFirstTapActsAtOnce() throws {
    var settings = GestureCore.defaultSettings
    settings.four_finger_taps = TapGroup(
      enabled: true, once: .copy, twice: .customShortcut, three_times: .none)
    let core = try GestureCore(settings: ActionSettings().forCore(settings))
    func points(_ count: Int) -> [Point] {
      (0..<count).map { Point(x: 0.3 + Float($0) * 0.1, y: 0.4) }
    }
    _ = try core.touch(atMs: 1000, device: 1, fingers: 4, points: points(4))
    _ = try core.touch(atMs: 1032, device: 1, fingers: 4, points: points(4))
    let commands = try core.touch(atMs: 1064, device: 1, fingers: 3, points: points(3))
    #expect(commands.contains(.run(.copy, gesture)))
  }
}

/// With a clipboard that no other app sees.
struct MacClipboardTests {
  @Test func everyFormSurvives() {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    let clipboard = MacClipboard(name: pasteboard.name)
    #expect(clipboard.isEmpty && clipboard.isReadable)
    #expect(clipboard.contents() == ClipboardContents())
    let contents = ClipboardContents(items: [
      [
        .init(type: "public.utf8-plain-text", data: Data("text".utf8)),
        .init(type: "org.example.own-form", data: Data([0, 1, 2])),
        .init(type: "org.nspasteboard.ConcealedType", data: Data()),
      ],
      [.init(type: "public.png", data: Data([9]))],
    ])
    clipboard.replace(with: contents)
    #expect(clipboard.contents() == contents)
    #expect(clipboard.text == "text")

    clipboard.replace(with: ClipboardContents())
    #expect(clipboard.isEmpty)
  }
}

/// An app can announce a form and then fail to deliver it.
struct BrokenPromiseTests {
  private final class Nobody: NSObject, NSPasteboardItemDataProvider {
    func pasteboard(
      _: NSPasteboard?, item _: NSPasteboardItem, provideDataForType _: NSPasteboard.PasteboardType
    ) {}
  }

  @Test func aFormThatCannotBeReadIsNotLeftOut() {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    let item = NSPasteboardItem()
    item.setString("text", forType: .string)
    item.setDataProvider(Nobody(), forTypes: [.init("org.example.promised")])
    pasteboard.writeObjects([item])
    #expect(MacClipboard(name: pasteboard.name).contents() == nil)
  }
}

/// Like `FakeDesktop` with a selection, but waiting takes real time.
private final class SlowDesktop: Desktop {
  let fake = FakeDesktop(copies: ("word", afterMs: 50))
  var clipboard: any Clipboard { fake.clipboard }
  var pointer: CGPoint { fake.pointer }
  var nowMs: Double { fake.nowMs }
  func isSameAppInFront(asAtMs ms: Double) -> Bool { fake.isSameAppInFront(asAtMs: ms) }
  func sleep(ms: Double) {
    Thread.sleep(forTimeInterval: ms / 1000)
    fake.sleep(ms: ms)
  }
  func post(_ input: Input) { fake.post(input) }
  func notifyDock(_ message: DockMessage) { fake.notifyDock(message) }
  func openInDefaultBrowser(_ url: URL, inBackground: Bool) {
    fake.openInDefaultBrowser(url, inBackground: inBackground)
  }
  func open(_ url: URL, in app: FrontApp, failed: @escaping @Sendable () -> Void) {
    fake.open(url, in: app, failed: failed)
  }
  func frontApp(at point: CGPoint) -> FrontApp? { nil }
  func link(at point: CGPoint, in app: FrontApp, while _: () -> Bool) -> Link? { nil }
}
