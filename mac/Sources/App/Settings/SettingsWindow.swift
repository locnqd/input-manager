import AppKit
import SwiftUI

/// The window with one page for each module and one for the app.
@MainActor
final class SettingsWindow {
  private let window: NSWindow
  private let model: AppModel

  init(model: AppModel, file: URL, showFile: @escaping () -> Void) {
    self.model = model
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 760, height: 620),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: true)
    window.title = "Input Manager"
    window.isReleasedWhenClosed = false
    window.contentViewController = NSHostingController(
      rootView: SettingsView(model: model, file: file, showFile: showFile))
    window.setContentSize(NSSize(width: 760, height: 620))
    window.center()
  }

  func open() {
    model.lookAgain()
    NSApplication.shared.activate()
    window.makeKeyAndOrderFront(nil)
  }
}
