import CoreGraphics
import Foundation

/// All that the actions need of macOS. `MacDesktop` is the real one, tests use
/// one that only writes down what it is asked.
public protocol Desktop: Sendable {
  var clipboard: any Clipboard { get }
  var pointer: CGPoint { get }
  var nowMs: Double { get }
  func sleep(ms: Double)

  /// The only way to press a key or a mouse button.
  func post(_ input: Input)

  func notifyDock(_ message: DockMessage)
  func openInDefaultBrowser(_ url: URL, inBackground: Bool)
  /// False if the app cannot open it.
  func open(_ url: URL, in app: FrontApp) -> Bool

  /// The app in front, if the topmost window at the point is one of its own.
  func frontApp(at point: CGPoint) -> FrontApp?
  func link(at point: CGPoint, in app: FrontApp) -> Link?
}

public enum Input: Equatable, Sendable {
  case key(Shortcut, isDown: Bool)
  case mouse(MouseButton, at: CGPoint, modifiers: CGEventFlags, isDown: Bool)
}

public enum MouseButton: Sendable {
  case left, right, middle
}

/// What the Dock is asked to show.
public enum DockMessage: String, Sendable {
  case missionControl = "com.apple.expose.awake"
  case appExpose = "com.apple.expose.front.awake"
  case launchpad = "com.apple.launchpad.toggle"
}

public struct FrontApp: Equatable, Sendable {
  public var processID: pid_t
  public var bundleURL: URL?
  public var kind: Kind

  public enum Kind: Sendable {
    case chromium, otherBrowser, noBrowser
  }

  public init(processID: pid_t, bundleURL: URL?, kind: Kind) {
    self.processID = processID
    self.bundleURL = bundleURL
    self.kind = kind
  }
}

/// A link on the screen. Some apps do not say where it leads.
public struct Link: Equatable, Sendable {
  public var url: URL?

  public init(url: URL?) {
    self.url = url
  }
}
