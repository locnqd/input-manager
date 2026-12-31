import AppKit
import ApplicationServices

/// The permission to press keys and to look at other apps' windows. macOS 27
/// lists it under "System & App Protection Override".
@MainActor
final class Permission {
  private static let settings = URL(
    string: "x-apple.systempreferences:com.apple.preference.security")!

  private(set) var isGranted = false
  var changed: () -> Void = {}
  private var timer: Timer?

  /// macOS does not tell when the user grants it, so the app looks again every
  /// 5 seconds, but only as long as it is missing.
  func check() {
    let granted = AXIsProcessTrusted()
    if granted {
      timer?.invalidate()
      timer = nil
    } else if timer == nil {
      timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.check() }
      }
    }
    guard granted != isGranted else { return }
    isGranted = granted
    changed()
  }

  func openSettings() {
    // Asking also puts the app on the list that the user has to find it in.
    let prompt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(prompt)
    showPrivacySettings()
  }

  func showPrivacySettings() {
    NSWorkspace.shared.open(Self.settings)
  }
}
