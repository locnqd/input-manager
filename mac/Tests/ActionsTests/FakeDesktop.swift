import CoreGraphics
import Foundation
import Synchronization

@testable import Actions

/// Writes down what the actions do, with the time. Nothing reaches the Mac, and
/// waiting takes no time.
final class FakeDesktop: Desktop, @unchecked Sendable {
  let fakeClipboard = FakeClipboard()
  var clipboard: any Clipboard { fakeClipboard }
  let pointer = CGPoint(x: 10, y: 20)

  /// The app in front, and the link under the pointer.
  let app: FrontApp?
  let link: Link?
  /// What the app in front copies, and how long it takes. Nil if nothing is
  /// selected.
  let copies: (text: String, afterMs: Double)?
  let opensLinks: Bool
  /// How long it takes to find a link, and what happens at the end of it.
  var linkTakesMs = 0.0
  /// How long the browser takes to refuse a link.
  var refusingTakesMs = 0.0
  /// Each look at the window under the pointer, and how long it takes.
  var looksTakeMs: [Double] = []
  var afterLink: @Sendable () -> Void = {}
  /// Another app is in front from then on.
  var leavesAtMs = Double.infinity
  /// And the first one again from then on.
  var isBackAtMs = Double.infinity

  private let written = Mutex<[String]>([])
  var log: [String] { written.withLock { $0 } }

  init(
    app: FrontApp? = nil, link: Link? = nil, copies: (text: String, afterMs: Double)? = nil,
    opensLinks: Bool = true
  ) {
    self.app = app
    self.link = link
    self.copies = copies
    self.opensLinks = opensLinks
  }

  var nowMs: Double { fakeClipboard.nowMs }
  func sleep(ms: Double) { fakeClipboard.wait(ms: ms) }
  func isSameAppInFront(asAtMs ms: Double) -> Bool { isAway(atMs: ms) == isAway(atMs: nowMs) }
  private func isAway(atMs ms: Double) -> Bool { ms >= leavesAtMs && ms < isBackAtMs }

  func post(_ input: Input) {
    switch input {
    case .key(let shortcut, let isDown):
      write("\(name(shortcut.modifiers))\(shortcut.keyCode) \(isDown ? "down" : "up")")
      if shortcut == .copy, isDown, let copies {
        fakeClipboard.write(copies.text, atMs: nowMs + copies.afterMs)
      }
    case .mouse(let button, let point, let modifiers, let isDown):
      write(
        "\(name(modifiers))\(button) \(isDown ? "down" : "up") at \(Int(point.x)),\(Int(point.y))")
    }
  }

  func notifyDock(_ message: DockMessage) { write("dock \(message)") }
  func openInDefaultBrowser(_ url: URL, inBackground: Bool) {
    write("open \(url.absoluteString)\(inBackground ? " in background" : "")")
  }
  func open(_ url: URL, in app: FrontApp, failed: @escaping @Sendable () -> Void) {
    write("open \(url.absoluteString) in the app")
    guard !opensLinks else { return }
    sleep(ms: refusingTakesMs)
    failed()
  }
  func frontApp(at point: CGPoint) -> FrontApp? {
    if !looksTakeMs.isEmpty { sleep(ms: looksTakeMs.removeFirst()) }
    return point == pointer && !isAway(atMs: nowMs) ? app : nil
  }
  func link(at point: CGPoint, in _: FrontApp, while _: () -> Bool) -> Link? {
    sleep(ms: linkTakesMs)
    afterLink()
    return point == pointer ? link : nil
  }

  private func write(_ text: String) { written.withLock { $0.append("\(Int(nowMs)) \(text)") } }

  private func name(_ modifiers: CGEventFlags?) -> String {
    // The keys that the user holds down stay as they are.
    guard let modifiers else { return "held " }
    return (modifiers.contains(.maskCommand) ? "cmd " : "")
      + (modifiers.contains(.maskShift) ? "shift " : "")
  }
}

/// A clipboard with a time of its own: others write to it while the actions
/// wait.
final class FakeClipboard: Clipboard {
  private struct State {
    var nowMs = 0.0
    var contents = ClipboardContents()
    var changeCount = 1
    var toCome: [(atMs: Double, text: String)] = []
    var copiedWhileReading: String?
    var isReadable = true
    var isComplete = true
    var readingTakesMs = 0.0
  }
  private let state = Mutex(State())

  static func contents(_ text: String) -> ClipboardContents {
    ClipboardContents(items: [[.init(type: "public.utf8-plain-text", data: Data(text.utf8))]])
  }

  var nowMs: Double { state.withLock { $0.nowMs } }
  var changeCount: Int { state.withLock { $0.changeCount } }
  var isEmpty: Bool { state.withLock { $0.contents.items.isEmpty } }

  var text: String? {
    state.withLock { state in
      let data = state.contents.items.first?.first { $0.type == "public.utf8-plain-text" }?.data
      if let newer = state.copiedWhileReading {
        state.copiedWhileReading = nil
        state.contents = Self.contents(newer)
        state.changeCount += 1
      }
      return data.map { String(decoding: $0, as: UTF8.self) }
    }
  }

  var isReadable: Bool {
    get { state.withLock { $0.isReadable } }
    set { state.withLock { $0.isReadable = newValue } }
  }
  /// If not, some form on it cannot be read.
  var isComplete: Bool {
    get { state.withLock { $0.isComplete } }
    set { state.withLock { $0.isComplete = newValue } }
  }
  /// As if an app or a question of macOS held it up.
  var readingTakesMs: Double {
    get { state.withLock { $0.readingTakesMs } }
    set { state.withLock { $0.readingTakesMs = newValue } }
  }

  func contents() -> ClipboardContents? {
    wait(ms: readingTakesMs)
    return state.withLock { $0.isReadable && $0.isComplete ? $0.contents : nil }
  }

  func replace(with contents: ClipboardContents) {
    state.withLock {
      $0.contents = contents
      $0.changeCount += 1
    }
  }

  func write(_ text: String, atMs ms: Double) { state.withLock { $0.toCome.append((ms, text)) } }

  /// The user copies at the worst moment: between reading and giving back.
  func userCopiesWhileItIsRead(_ text: String) {
    state.withLock { $0.copiedWhileReading = text }
  }

  func wait(ms: Double) {
    state.withLock { state in
      state.nowMs += ms
      for (_, text) in state.toCome.filter({ $0.atMs <= state.nowMs }) {
        state.contents = Self.contents(text)
        state.changeCount += 1
      }
      state.toCome.removeAll { $0.atMs <= state.nowMs }
    }
  }
}
