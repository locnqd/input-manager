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
  private let everyS: Double
  private let isTrusted: () -> Bool
  private var timer: Timer?

  init(everyS: Double = 3, isTrusted: @escaping () -> Bool = { AXIsProcessTrusted() }) {
    self.everyS = everyS
    self.isTrusted = isTrusted
  }

  /// macOS does not tell when the user grants it or takes it away, so the app
  /// goes on looking. Without the permission, the scroll gate could hold up all
  /// scrolling of the Mac.
  func check() {
    if timer == nil {
      let timer = Timer(timeInterval: everyS, repeats: true) {
        [weak self] _ in
        MainActor.assumeIsolated { self?.check() }
      }
      // Lets macOS do it together with other work, which saves energy.
      timer.tolerance = everyS / 3
      // Also while a menu is open.
      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }
    let granted = isTrusted()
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
