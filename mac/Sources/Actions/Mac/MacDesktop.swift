import AppKit

/// The real macOS behind the actions.
public struct MacDesktop: Desktop {
  public let clipboard: any Clipboard = MacClipboard()

  public init() {
    // It has to begin to look before the first action.
    _ = FrontAppWatch.shared
  }

  public var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }

  public var nowMs: Double { Self.uptimeMs }
  static var uptimeMs: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000 }

  public func isSameAppInFront(asAtMs ms: Double) -> Bool {
    FrontAppWatch.shared.isSameApp(asAtMs: ms)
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
      bundleID: app.bundleIdentifier, name: app.localizedName)
  }

  public func link(
    at point: CGPoint, in app: FrontApp, while isWanted: () -> Bool
  ) -> Link? {
    withoutActuallyEscaping(isWanted) { isWanted in
      LinkFinder(
        processID: app.processID, isBrowser: app.isBrowser, isChromium: app.isChromium,
        app: AccessibilityElement.app(app.processID),
        wholeScreen: AccessibilityElement.wholeScreen(),
        isWanted: isWanted
      ).link(at: point)
    }
  }
}

// MARK: - Opening addresses

/// None of these waits until the other app has started.
extension MacDesktop {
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
    NSWorkspace.shared.open(url, configuration: configuration) { browser, _ in
      let now = NSWorkspace.shared.frontmostApplication?.processIdentifier
      if Self.bringsBack(
        before?.processIdentifier, browser: browser?.processIdentifier, inFrontNow: now)
      {
        before?.activate()
      }
    }
  }

  /// A browser may take long to start. If the user went on to a third app
  /// meanwhile, that one stays in front.
  static func bringsBack(_ before: pid_t?, browser: pid_t?, inFrontNow now: pid_t?) -> Bool {
    now == nil || now == before || now == browser
  }

  public func open(_ url: URL, in app: FrontApp, failed: @escaping @Sendable () -> Void) {
    guard let bundleURL = app.bundleURL else { return failed() }
    NSWorkspace.shared.open(
      [url], withApplicationAt: bundleURL, configuration: NSWorkspace.OpenConfiguration()
    ) { _, error in
      if error != nil { failed() }
    }
  }
}

// MARK: - Events

extension Input {
  var event: CGEvent? {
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
      if let modifiers { event?.flags = modifiers }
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
