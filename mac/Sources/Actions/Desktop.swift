import CoreGraphics
import Foundation

/// All that the actions need of macOS. `MacDesktop` is the real one, tests use
/// one that only writes down what it is asked.
public protocol Desktop: Sendable {
  var clipboard: any Clipboard { get }
  var pointer: CGPoint { get }
  var nowMs: Double { get }
  func sleep(ms: Double)
  /// Whether the app in front was there at that time too, by `nowMs`.
  func isSameAppInFront(asAtMs ms: Double) -> Bool

  /// The only way to press a key or a mouse button.
  func post(_ input: Input)

  func notifyDock(_ message: DockMessage)
  func openInDefaultBrowser(_ url: URL, inBackground: Bool)
  /// Does not wait. `failed` is called later, from any thread, if the app cannot
  /// open it.
  func open(_ url: URL, in app: FrontApp, failed: @escaping @Sendable () -> Void)

  /// The app in front, if the topmost window at the point is one of its own.
  func frontApp(at point: CGPoint) -> FrontApp?
  /// Gives up as soon as `isWanted` says no.
  func link(at point: CGPoint, in app: FrontApp, while isWanted: () -> Bool) -> Link?
}

public enum Input: Equatable, Sendable {
  case key(Shortcut, isDown: Bool)
  /// Without modifiers, those count that the user holds down.
  case mouse(MouseButton, at: CGPoint, modifiers: CGEventFlags?, isDown: Bool)
}

public enum MouseButton: Sendable {
  case left, right, middle
}

/// What the Dock is asked to show.
public enum DockMessage: String, Sendable {
  case missionControl = "com.apple.expose.awake"
  case appExpose = "com.apple.expose.front.awake"
  /// Shows "Apps" since macOS 26. Its `Apps.app` sends the same message and does
  /// nothing else (seen in macOS 27.3).
  case launchpad = "com.apple.launchpad.toggle"
}

public struct FrontApp: Equatable, Sendable {
  public var processID: pid_t
  public var bundleURL: URL?
  public var isBrowser: Bool
  /// Apps built on Chromium need to be asked before they show their links.
  public var isChromium: Bool

  public init(processID: pid_t, bundleURL: URL?, isBrowser: Bool, isChromium: Bool) {
    self.processID = processID
    self.bundleURL = bundleURL
    self.isBrowser = isBrowser
    self.isChromium = isChromium
  }
}

/// A link on the screen. Some apps do not say where it leads.
public struct Link: Equatable, Sendable {
  public var url: URL?

  public init(url: URL?) {
    self.url = url
  }
}
