import CoreGraphics
import Dispatch
import Foundation
import InputCore
import Synchronization

/// Runs one action after the other, so that their keys never mix. It has a queue
/// of its own: while an action waits, the Host goes on.
///
/// An action is dropped if it could not start in time, or if another app came to
/// the front meanwhile: it was meant for the window that was there. `Permit`
/// holds the rules.
public final class ActionQueue: Sendable {
  /// Some apps miss a key that is released at once.
  static let holdMs = 15.0

  private struct Door {
    var isOpen = true
    /// Goes up when everything that waits is dropped.
    var run = 0
    var settings: ActionSettings
  }

  private let queue = DispatchQueue(label: "Actions", qos: .userInteractive)
  private let door: Mutex<Door>
  private let desktop: any Desktop
  private let searchEnded: @Sendable (SearchProblem?) -> Void
  private let log: @Sendable (String) -> Void

  /// `searchEnded` hears after each search whether it could be tried at all.
  public init(
    desktop: any Desktop, settings: ActionSettings = ActionSettings(),
    searchEnded: @escaping @Sendable (SearchProblem?) -> Void = { _ in },
    log: @escaping @Sendable (String) -> Void = { _ in }
  ) {
    self.desktop = desktop
    door = Mutex(Door(settings: settings))
    self.searchEnded = searchEnded
    self.log = log
  }

  /// `dueAtMs` is when the gesture called for the action, by the clock of the
  /// desktop.
  public func run(_ action: Action, for gesture: Gesture, dueAtMs: Double) {
    let now = door.withLock { $0 }
    guard now.isOpen else { return }
    let desktop = desktop
    let permit = Permit(
      isCurrent: { [self] in door.withLock { $0.isOpen && $0.run == now.run } },
      isInTime: { desktop.nowMs - dueAtMs <= Permit.mostAgeMs },
      isInSameApp: { !action.isForAppInFront || desktop.frontAppSinceMs <= dueAtMs })
    queue.async {
      if let refusal = permit.refusal { return self.drop(action, because: refusal) }
      self.start(action, for: gesture, now.settings, permit)
    }
  }

  /// What waits is dropped. What has begun ends.
  public func dropWaiting() {
    door.withLock { $0.run += 1 }
  }

  /// The new settings count for every action from now on. What waits belongs to
  /// the old ones, and is dropped.
  public func change(to settings: ActionSettings) {
    door.withLock {
      $0.run += 1
      $0.settings = settings
    }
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

  private func start(
    _ action: Action, for gesture: Gesture, _ settings: ActionSettings, _ permit: Permit
  ) {
    if let shortcut = Shortcut.of(action) { return press(shortcut) }
    switch action {
    case .customShortcut:
      if let shortcut = settings.customShortcuts[gesture] { press(shortcut) }
    case .middleClick: click(.middle, at: desktop.pointer)
    case .rightClick: click(.right, at: desktop.pointer)
    case .searchGoogle:
      searchOrOpenLink(permit, inBackground: settings.opensLinksInBackground)
    case .missionControl: desktop.notifyDock(.missionControl)
    case .appExpose: desktop.notifyDock(.appExpose)
    case .launchpad: desktop.notifyDock(.launchpad)
    default: break
    }
  }

  /// A search says why it did nothing, as nobody can see it otherwise. Whoever
  /// switched it off or went to another app knows.
  private func drop(_ action: Action, because refusal: Permit.Refusal) {
    log("\(action.name ?? "unknown") dropped: \(refusal.rawValue)")
    if action == .searchGoogle, refusal == .tooLate { searchEnded(.tookTooLong) }
  }

  /// Searches for the selected text. If there is none, opens the link that the
  /// pointer was on when the gesture ended.
  private func searchOrOpenLink(_ permit: Permit, inBackground: Bool) {
    let point = desktop.pointer
    let selection = SelectedText(desktop: desktop, permit: permit, press: press).read()
    switch selection {
    case .outOfReach(let problem): return searchEnded(problem)
    case .refused(let refusal): return drop(.searchGoogle, because: refusal)
    case .text(let text):
      // The app may have taken long to copy it. A search that was switched off
      // by now still ends.
      if let refusal = permit.refusal, refusal != .switchedOff {
        return drop(.searchGoogle, because: refusal)
      }
      var search = URLComponents(string: "https://www.google.com/search")!
      search.queryItems = [URLQueryItem(name: "q", value: text)]
      if let url = search.url { desktop.openInDefaultBrowser(url, inBackground: false) }
    case .nothing:
      let refusal = LinkOpener(
        desktop: desktop, permit: permit, inBackground: inBackground,
        click: { [self] in click(.left, at: $0, modifiers: $1) },
        later: { [self] work in
          queue.async {
            if let refusal = permit.refusal { return self.drop(.searchGoogle, because: refusal) }
            work()
          }
        }
      ).openLink(at: point)
      if let refusal { return drop(.searchGoogle, because: refusal) }
    }
    searchEnded(nil)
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

extension Action {
  /// These look the same whatever app is in front.
  fileprivate var isForAppInFront: Bool {
    ![.missionControl, .launchpad, .spotlight].contains(self)
  }
}
