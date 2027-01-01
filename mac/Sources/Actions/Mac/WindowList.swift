import ApplicationServices
import CoreGraphics
import Foundation

/// A window on the screen, as macOS lists it.
struct ScreenWindow: Equatable {
  let owner: pid_t
  /// 0 for the normal windows of apps, more for what lies above them.
  let layer: Int
  let opacity: Double
  let frame: CGRect
}

enum WindowList {
  /// The process whose normal window gets a click at the point. Nil if that is
  /// something else, such as the menu bar or the Dock.
  static func owner(at point: CGPoint) -> pid_t? {
    owner(at: point, of: windows(), onScreen: screen(at: point)) {
      let hit = AccessibilityElement.wholeScreen().hit(at: point)
      return hit?.window?.processID ?? hit?.processID
    }
  }

  /// `windows` go from front to back. `clicked` asks macOS which process is
  /// under the point, which can take a moment.
  ///
  /// Some apps lay a window over everything that nobody can see, and that lets
  /// clicks through. macOS does not say so in its list. So a window is only
  /// passed over if it can be such a one, and if macOS names the app behind it.
  static func owner(
    at point: CGPoint, of windows: [ScreenWindow], onScreen screen: CGRect?,
    clicked: () -> pid_t?
  ) -> pid_t? {
    let covering = windows.filter { $0.frame.contains(point) }
    guard let normal = covering.firstIndex(where: { $0.layer == 0 }) else { return nil }
    let owner = covering[normal].owner
    let above = covering[..<normal]
    if above.isEmpty { return owner }
    // A window that covers a part of the screen can be seen, as far as anybody
    // can tell. One over all of it hides the link, or the click goes through it.
    let canBeInvisible = above.allSatisfy { window in
      window.layer > 0
        && (window.opacity == 0 || screen.map(window.frame.contains) ?? false)
    }
    return canBeInvisible && clicked() == owner ? owner : nil
  }

  private static func windows() -> [ScreenWindow] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]] ?? []
    return list.compactMap { window in
      guard let owner = window[kCGWindowOwnerPID] as? pid_t,
        let layer = window[kCGWindowLayer] as? Int,
        let bounds = window[kCGWindowBounds] as? NSDictionary,
        let frame = CGRect(dictionaryRepresentation: bounds)
      else { return nil }
      let opacity = window[kCGWindowAlpha] as? Double ?? 1
      return ScreenWindow(owner: owner, layer: layer, opacity: opacity, frame: frame)
    }
  }

  private static func screen(at point: CGPoint) -> CGRect? {
    var display = CGDirectDisplayID()
    var count: UInt32 = 0
    guard CGGetDisplaysWithPoint(point, 1, &display, &count) == .success, count > 0
    else { return nil }
    return CGDisplayBounds(display)
  }
}
