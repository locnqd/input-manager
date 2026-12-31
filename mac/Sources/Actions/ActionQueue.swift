import CoreGraphics
import Dispatch
import Foundation
import InputCore
import Synchronization

/// Runs one action after the other, so that their keys never mix. It has a queue
/// of its own: while an action waits, the Host goes on.
///
/// An action that could not start in time is dropped: whatever held it up, the
/// window that it was meant for may be gone. `Permit` holds the rule.
public final class ActionQueue: Sendable {
  /// Some apps miss a key that is released at once.
  static let holdMs = 15.0

  private struct Door {
    var isOpen = true
    /// Goes up when everything that waits is dropped.
    var run = 0
  }

  private let queue = DispatchQueue(label: "Actions", qos: .userInteractive)
  private let door = Mutex(Door())
  private let desktop: any Desktop
  private let settings: ActionSettings
  private let searchEnded: @Sendable (SearchProblem?) -> Void
  private let log: @Sendable (String) -> Void

  /// `searchEnded` hears after each search whether it could be tried at all.
  public init(
    desktop: any Desktop, settings: ActionSettings = ActionSettings(),
    searchEnded: @escaping @Sendable (SearchProblem?) -> Void = { _ in },
    log: @escaping @Sendable (String) -> Void = { _ in }
  ) {
    self.desktop = desktop
    self.settings = settings
    self.searchEnded = searchEnded
    self.log = log
  }

  /// `dueAtMs` is when the gesture called for the action, by the clock of the
  /// desktop.
  public func run(_ action: Action, for gesture: Gesture, dueAtMs: Double) {
    guard let run = door.withLock({ $0.isOpen ? $0.run : nil }) else { return }
    let desktop = desktop
    let permit = Permit(
      isCurrent: { [self] in door.withLock { $0.isOpen && $0.run == run } },
      isInTime: { desktop.nowMs - dueAtMs <= Permit.mostAgeMs })
    queue.async { self.start(action, for: gesture, permit) }
  }

  /// What waits is dropped. What has begun ends.
  public func dropWaiting() {
    door.withLock { $0.run += 1 }
  }

  /// Closed, it drops what waits, and takes nothing new until it is open again.
  public func setOpen(_ isOpen: Bool) {
    door.withLock {
      if $0.isOpen, !isOpen { $0.run += 1 }
      $0.isOpen = isOpen
    }
  }

  /// Drops what waits, and returns when the action that has begun is over and
  /// the clipboard is given back. To be called before the app quits.
  public func finish() {
    setOpen(false)
    settle()
  }

  /// Returns when nothing waits any more.
  func settle() {
    queue.sync {}
  }

  private func start(_ action: Action, for gesture: Gesture, _ permit: Permit) {
    guard permit.mayStart else {
      return log("\(action.name ?? "unknown") dropped: too late, or switched off")
    }
    if let shortcut = Shortcut.of(action) { return press(shortcut) }
    switch action {
    case .customShortcut:
      if let shortcut = settings.customShortcuts[gesture] { press(shortcut) }
    case .middleClick: click(.middle, at: desktop.pointer)
    case .rightClick: click(.right, at: desktop.pointer)
    case .searchGoogle: searchOrOpenLink(permit)
    case .missionControl: desktop.notifyDock(.missionControl)
    case .appExpose: desktop.notifyDock(.appExpose)
    case .launchpad: desktop.notifyDock(.launchpad)
    default: break
    }
  }

  /// Searches for the selected text. If there is none, opens the link that the
  /// pointer was on when the gesture ended.
  private func searchOrOpenLink(_ permit: Permit) {
    let point = desktop.pointer
    let selection = SelectedText(desktop: desktop, permit: permit, press: press).read()
    if case .outOfReach(let problem) = selection { return searchEnded(problem) }
    searchEnded(nil)
    guard permit.isInTime() else { return log("search dropped: it took too long") }
    switch selection {
    case .text(let text):
      var search = URLComponents(string: "https://www.google.com/search")!
      search.queryItems = [URLQueryItem(name: "q", value: text)]
      if let url = search.url { desktop.openInDefaultBrowser(url, inBackground: false) }
    case .nothing:
      LinkOpener(
        desktop: desktop, permit: permit, inBackground: settings.opensLinksInBackground,
        click: { [self] in click(.left, at: $0, modifiers: $1) },
        later: { [self] work in queue.async { if permit.mayStart { work() } } }
      ).openLink(at: point)
    case .outOfReach: break
    }
  }

  private func press(_ shortcut: Shortcut) {
    desktop.post(.key(shortcut, isDown: true))
    desktop.sleep(ms: Self.holdMs)
    desktop.post(.key(shortcut, isDown: false))
  }

  /// Without modifiers, the click has those that the user holds down.
  private func click(_ button: MouseButton, at point: CGPoint, modifiers: CGEventFlags? = nil) {
    desktop.post(.mouse(button, at: point, modifiers: modifiers, isDown: true))
    desktop.sleep(ms: Self.holdMs)
    desktop.post(.mouse(button, at: point, modifiers: modifiers, isDown: false))
  }
}
