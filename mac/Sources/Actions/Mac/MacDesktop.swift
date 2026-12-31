import AppKit

/// The real macOS behind the actions.
public struct MacDesktop: Desktop {
  public let clipboard: any Clipboard = MacClipboard()

  public init() {}

  public var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }

  public var nowMs: Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000
  }

  public func sleep(ms: Double) {
    Thread.sleep(forTimeInterval: ms / 1000)
  }

  public func post(_ input: Input) {
    input.event?.post(tap: .cghidEventTap)
  }

  public func notifyDock(_ message: DockMessage) {
    _ = coreDockSendNotification?(message.rawValue as CFString, 0)
  }

  public func frontApp(at point: CGPoint) -> FrontApp? {
    guard let app = NSWorkspace.shared.frontmostApplication,
      WindowList.owner(at: point) == app.processIdentifier
    else { return nil }
    return FrontApp(
      processID: app.processIdentifier, bundleURL: app.bundleURL,
      kind: .of(bundleID: app.bundleIdentifier, name: app.localizedName))
  }

  public func link(at point: CGPoint, in app: FrontApp) -> Link? {
    LinkFinder(app: app).link(at: point)
  }
}

// MARK: - Opening addresses

extension MacDesktop {
  /// How long the next action waits for a browser to start.
  private static let openPatience = DispatchTimeInterval.seconds(2)

  public func openInDefaultBrowser(_ url: URL, inBackground: Bool) {
    guard inBackground else {
      NSWorkspace.shared.open(url)
      return
    }
    // The browser comes to the front although it is asked not to, so the app
    // that was there is brought back.
    let before = NSWorkspace.shared.frontmostApplication
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    _ = Self.wait { done in
      NSWorkspace.shared.open(url, configuration: configuration) { _, error in
        before?.activate()
        done(error == nil)
      }
    }
  }

  public func open(_ url: URL, in app: FrontApp) -> Bool {
    guard let bundleURL = app.bundleURL else { return false }
    return Self.wait { done in
      NSWorkspace.shared.open(
        [url], withApplicationAt: bundleURL, configuration: NSWorkspace.OpenConfiguration()
      ) { _, error in done(error == nil) }
    }
  }

  /// An app that takes too long counts as a success: it may still open the
  /// address, and nothing may happen twice.
  private static func wait(for work: (@escaping @Sendable (Bool) -> Void) -> Void) -> Bool {
    let answered = DispatchSemaphore(value: 0)
    let answer = Answer()
    work { succeeded in
      answer.succeeded = succeeded
      answered.signal()
    }
    guard answered.wait(timeout: .now() + openPatience) == .success else { return true }
    return answer.succeeded
  }

  /// Written before the signal and read after it.
  private final class Answer: @unchecked Sendable {
    var succeeded = false
  }
}

// MARK: - Events

extension Input {
  fileprivate var event: CGEvent? {
    switch self {
    case .key(let shortcut, let isDown):
      let event = CGEvent(
        keyboardEventSource: nil, virtualKey: shortcut.keyCode, keyDown: isDown)
      event?.flags = shortcut.modifiers
      return event
    case .mouse(let button, let point, let modifiers, let isDown):
      let (down, up, number) = button.eventTypes
      let event = CGEvent(
        mouseEventSource: nil, mouseType: isDown ? down : up, mouseCursorPosition: point,
        mouseButton: number)
      event?.flags = modifiers
      event?.setIntegerValueField(.mouseEventClickState, value: 1)
      return event
    }
  }
}

extension MouseButton {
  fileprivate var eventTypes: (down: CGEventType, up: CGEventType, CGMouseButton) {
    switch self {
    case .left: (.leftMouseDown, .leftMouseUp, .left)
    case .right: (.rightMouseDown, .rightMouseUp, .right)
    case .middle: (.otherMouseDown, .otherMouseUp, .center)
    }
  }
}

/// macOS has no documented way to ask the Dock for these views. If a later
/// macOS lacks this function, the actions do nothing.
private let coreDockSendNotification: (@convention(c) (CFString, Int32) -> Int32)? = {
  let anywhere = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
  return dlsym(anywhere, "CoreDockSendNotification").map {
    unsafeBitCast($0, to: (@convention(c) (CFString, Int32) -> Int32).self)
  }
}()
