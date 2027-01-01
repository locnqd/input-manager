import AppKit
import Observation

/// Whether ⌘, and ⌘Q reach the panel. Else ⌘Q would quit the app in front.
///
/// macOS gives keys to a window only if its app is active, and an app can ask
/// for that, but never be sure of it. So the panel shows its keys only while
/// they really work.
@MainActor @Observable
final class PanelKeys {
  private(set) var reachThePanel = false
  @ObservationIgnored private let focus: Focus
  @ObservationIgnored private var giveBack: (() -> Void)?
  @ObservationIgnored private var makesWay = false

  init(focus: Focus) { self.focus = focus }

  /// After the panel is shown.
  func panelOpened(byClick: Bool) {
    makesWay = false
    giveBack = focus.appToGoBackTo()
    // Not by itself, such as after login: the user may be typing elsewhere.
    if byClick { focus.askToBeActive() }
    appBecameActive()
  }

  /// macOS may say yes only a moment after it was asked.
  func appBecameActive() {
    if focus.isActive(), focus.isPanelShown(), !makesWay { focus.makePanelKey() }
    lookAgain()
  }

  /// A window became key, or something no longer is key or active.
  func lookAgain() {
    reachThePanel = focus.isActive() && focus.isPanelShown() && focus.isPanelKey()
  }

  /// This app opens a window of its own, which gets the keys. The panel still
  /// counts as shown while it fades.
  func makeWayForWindow() {
    giveBack = nil
    makesWay = true
  }

  /// The app that was in front gets its keys back, unless the user has gone to
  /// another one.
  func panelClosed() {
    if focus.isActive() { giveBack?() }
    giveBack = nil
    lookAgain()
  }
}

extension PanelKeys {
  /// What macOS is asked.
  struct Focus {
    var isActive: () -> Bool
    var askToBeActive: () -> Void
    /// Nothing if this app is in front itself.
    var appToGoBackTo: () -> (() -> Void)?
    var isPanelShown: () -> Bool
    var isPanelKey: () -> Bool
    var makePanelKey: () -> Void
  }
}

extension PanelKeys.Focus {
  @MainActor static func of(_ panel: NSPopover) -> Self {
    var window: NSWindow? { panel.contentViewController?.view.window }
    return Self(
      isActive: { NSApplication.shared.isActive },
      askToBeActive: { NSApplication.shared.activate() },
      appToGoBackTo: {
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else { return nil }
        return {
          NSApplication.shared.yieldActivation(to: app)
          app.activate(from: .current)
        }
      },
      isPanelShown: { panel.isShown },
      isPanelKey: { window?.isKeyWindow ?? false },
      makePanelKey: { window?.makeKey() })
  }
}
