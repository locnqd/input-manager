import AppKit

/// A place at the menu bar icon for a popover that leaves the keyboard alone.
///
/// macOS gives the keyboard to a popover that hangs on the icon itself, even if
/// it never becomes the key window: what the user types is lost then. On an
/// unseen window in front of the icon, that does not happen.
@MainActor
final class QuietPlace {
  private let icon: NSStatusBarButton
  private let window = NSPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  private var clicks: Any?

  init(at icon: NSStatusBarButton) {
    self.icon = icon
    window.isReleasedWhenClosed = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.ignoresMouseEvents = true
    window.level = .statusBar
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.setAccessibilityElement(false)
  }

  /// At the start of the app, the icon only gets its place a moment later. In a
  /// full menu bar it may never get one: then nothing is shown.
  func whenThere(_ show: @escaping () -> Void) {
    Task {
      var last: NSRect?
      for _ in 1...40 {
        // It may have a size, but still be on its way.
        if let place, place == last { return show() }
        last = place
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
  }

  func show(_ popover: NSPopover) {
    leave()
    guard let place, let view = window.contentView else { return }
    window.setFrame(place, display: false)
    window.orderFrontRegardless()
    // macOS makes a popover the key window if it sees something to operate in it
    // just then.
    let content = popover.contentViewController?.view
    content?.isHidden = true
    popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    content?.isHidden = false
    // Without the keyboard, the popover may not notice a click in another app.
    clicks = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak popover] _ in popover?.performClose(nil) }
  }

  func leave() {
    if let clicks { NSEvent.removeMonitor(clicks) }
    clicks = nil
    window.orderOut(nil)
  }

  private var place: NSRect? {
    guard let there = icon.window, there.frame.height > 0 else { return nil }
    return there.convertToScreen(icon.convert(icon.bounds, to: nil))
  }
}
