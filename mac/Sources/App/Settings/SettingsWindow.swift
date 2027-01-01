import AppKit
import SwiftUI

/// The window with one page for each module and one for the app. It takes more
/// memory than all the rest of the app, so it is only there while it is open.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
  static let size = NSSize(width: 760, height: 620)

  private(set) var window: NSWindow?
  private var frame: NSRect?
  let place: SettingsPlace
  private let model: AppModel
  private let file: URL
  private let showFile: () -> Void

  init(model: AppModel, file: URL, showFile: @escaping () -> Void) {
    self.model = model
    self.file = file
    self.showFile = showFile
    place = SettingsPlace(page: model.entries.first?.id ?? SettingsPlace.appPage)
  }

  func open() {
    model.lookAgain()
    // The user asked for the window. macOS may refuse the newer `activate()`.
    NSApplication.shared.activate(ignoringOtherApps: true)
    bringBack().makeKeyAndOrderFront(nil)
  }

  /// The window that is there, or a new one where the last one was.
  func bringBack() -> NSWindow {
    if let window { return window }
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: Self.size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: true)
    window.title = "Input Manager"
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.contentViewController = NSHostingController(
      rootView: SettingsView(model: model, file: file, place: place, showFile: showFile))
    window.setContentSize(Self.size)
    if let frame { window.setFrame(frame, display: false) } else { window.center() }
    self.window = window
    return window
  }

  func windowWillClose(_: Notification) {
    frame = window?.frame
    window = nil
  }
}
