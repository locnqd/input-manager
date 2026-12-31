import Actions
import AppKit
import SwiftUI

/// A button that takes the next key pressed for the shortcut. Escape leaves it
/// as it was. While it waits, the key does nothing else in this app.
struct ShortcutRecorder: View {
  /// What VoiceOver calls it, such as "Shortcut for tap with 3 fingers".
  let name: String
  @Binding var shortcut: Shortcut?
  @State private var monitor: Any?

  var body: some View {
    HStack {
      if monitor != nil {
        Text("Press Escape to cancel").foregroundStyle(.secondary)
      }
      Button(title) { monitor == nil ? begin() : end() }
        .accessibilityLabel(name)
        .accessibilityValue(title)
    }
    .onDisappear(perform: end)
    .onReceive(
      NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)
    ) { _ in end() }
  }

  private var title: String {
    if monitor != nil { return "Press the Keys…" }
    return shortcut?.title ?? "Record Shortcut…"
  }

  private func begin() {
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      if let recorded = Shortcut(recordedFrom: event) { shortcut = recorded }
      end()
      return nil
    }
  }

  private func end() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }
}

extension Shortcut {
  /// Nothing for Escape alone.
  init?(recordedFrom event: NSEvent) {
    let known: [(NSEvent.ModifierFlags, CGEventFlags)] = [
      (.command, .maskCommand), (.shift, .maskShift), (.option, .maskAlternate),
      (.control, .maskControl),
    ]
    var modifiers: CGEventFlags = []
    for (held, flag) in known where event.modifierFlags.contains(held) { modifiers.insert(flag) }
    let escape: UInt16 = 53
    if event.keyCode == escape, modifiers.isEmpty { return nil }
    self.init(event.keyCode, modifiers)
  }
}
