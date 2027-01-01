import AppKit
import Observation
import SwiftUI

/// Whether ⌘, and ⌘Q reach the panel. Else ⌘Q would quit the app in front.
@MainActor @Observable
final class PanelKeys {
  fileprivate(set) var reachThePanel = false
}

/// The icon in the menu bar, with its panel.
///
/// The panel never makes this app the active one. A popover of a menu bar icon
/// gets the keyboard as soon as it is the key window, while the other app stays
/// in front. When it closes, macOS gives the keyboard back.
@MainActor
final class StatusIcon: NSObject, NSPopoverDelegate {
  var willOpen: () -> Void = {}
  let keys = PanelKeys()
  let panel = NSPopover()

  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private lazy var quietPlace = item.button.map { QuietPlace(at: $0) }
  private var note: NSPopover?

  init(model: AppModel) {
    super.init()
    let controller = NSHostingController(rootView: PanelView(model: model, keys: keys))
    controller.sizingOptions = .preferredContentSize
    panel.contentViewController = controller
    panel.behavior = .transient
    panel.delegate = self
    item.button?.image = MenuIcon.image
    item.button?.setAccessibilityLabel("Input Manager")
    item.button?.target = self
    item.button?.action = #selector(clicked)
    for change in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(keyWindowChanged), name: change, object: nil)
    }
  }

  /// The icon is pale while no gesture can work.
  var isActive = false {
    didSet { item.button?.appearsDisabled = !isActive }
  }

  @objc func clicked() {
    if panel.isShown { return closePanel() }
    guard let button = item.button else { return }
    getReady()
    panel.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    panelWindow?.makeKey()
  }

  /// The user did not ask for it and may be typing: it takes no keys.
  func openByItself() {
    quietPlace?.whenThere { [self] in
      guard !panel.isShown else { return }
      getReady()
      quietPlace?.show(panel)
    }
  }

  func closePanel() { panel.performClose(nil) }

  /// Shows a note below the icon. It takes no keys away from the app in front,
  /// and goes with the next click.
  func tell(_ text: String) {
    guard !panel.isShown else { return }
    note?.close()
    let note = NSPopover()
    note.behavior = .transient
    note.delegate = self
    note.contentViewController = NSHostingController(
      rootView: Text(text).frame(width: 300, alignment: .leading).padding(14))
    self.note = note
    quietPlace?.show(note)
  }

  func popoverDidClose(_: Notification) {
    if !panel.isShown, note?.isShown != true { quietPlace?.leave() }
  }

  private var panelWindow: NSWindow? { panel.contentViewController?.view.window }

  private func getReady() {
    note?.close()
    willOpen()
  }

  @objc private func keyWindowChanged() {
    keys.reachThePanel = panelWindow?.isKeyWindow ?? false
  }
}
