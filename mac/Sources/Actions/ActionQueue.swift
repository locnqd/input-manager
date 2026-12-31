import CoreGraphics
import Dispatch
import Foundation
import InputCore

/// Runs one action after the other, so that their keys never mix. It has a queue
/// of its own: while an action waits, the Host goes on.
public final class ActionQueue: Sendable {
  /// Some apps miss a key that is released at once.
  static let holdMs = 15.0

  private let queue = DispatchQueue(label: "Actions", qos: .userInteractive)
  private let desktop: any Desktop
  private let settings: ActionSettings

  public init(desktop: any Desktop, settings: ActionSettings = ActionSettings()) {
    self.desktop = desktop
    self.settings = settings
  }

  public func run(_ action: Action, for gesture: Gesture) {
    queue.async { self.perform(action, for: gesture) }
  }

  /// Returns when every action so far has ended, and the clipboard is given
  /// back. To be called before the app quits.
  public func finish() {
    queue.sync {}
  }

  private func perform(_ action: Action, for gesture: Gesture) {
    if let shortcut = Shortcut.of(action) { return press(shortcut) }
    switch action {
    case .customShortcut:
      if let shortcut = settings.customShortcuts[gesture] { press(shortcut) }
    case .middleClick: click(.middle, at: desktop.pointer)
    case .rightClick: click(.right, at: desktop.pointer)
    case .searchGoogle: searchOrOpenLink()
    case .missionControl: desktop.notifyDock(.missionControl)
    case .appExpose: desktop.notifyDock(.appExpose)
    case .launchpad: desktop.notifyDock(.launchpad)
    default: break
    }
  }

  /// Searches for the selected text. If there is none, opens the link that the
  /// pointer was on when the gesture ended.
  private func searchOrOpenLink() {
    let point = desktop.pointer
    if let text = SelectedText(desktop: desktop, press: press).read() {
      var search = URLComponents(string: "https://www.google.com/search")!
      search.queryItems = [URLQueryItem(name: "q", value: text)]
      if let url = search.url { desktop.openInDefaultBrowser(url, inBackground: false) }
    } else {
      LinkOpener(
        desktop: desktop, inBackground: settings.opensLinksInBackground, click: click
      ).openLink(at: point)
    }
  }

  private func press(_ shortcut: Shortcut) {
    desktop.post(.key(shortcut, isDown: true))
    desktop.sleep(ms: Self.holdMs)
    desktop.post(.key(shortcut, isDown: false))
  }

  private func click(_ button: MouseButton, at point: CGPoint) {
    click(button, at: point, modifiers: [])
  }

  private func click(_ button: MouseButton, at point: CGPoint, modifiers: CGEventFlags) {
    desktop.post(.mouse(button, at: point, modifiers: modifiers, isDown: true))
    desktop.sleep(ms: Self.holdMs)
    desktop.post(.mouse(button, at: point, modifiers: modifiers, isDown: false))
  }
}
