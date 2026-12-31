import CoreGraphics
import Foundation

enum WindowList {
  /// The process whose window is on top at the point. Nil if that is no normal
  /// window, such as the menu bar or the Dock.
  static func owner(at point: CGPoint) -> pid_t? {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[CFString: Any]] ?? []
    // The list goes from front to back.
    let top = windows.first { window in
      let bounds = window[kCGWindowBounds] as? NSDictionary
      return bounds.flatMap { CGRect(dictionaryRepresentation: $0) }?.contains(point) ?? false
    }
    guard let top, top[kCGWindowLayer] as? Int == 0 else { return nil }
    return top[kCGWindowOwnerPID] as? pid_t
  }
}
