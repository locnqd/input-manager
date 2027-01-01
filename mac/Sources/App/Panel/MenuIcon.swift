import AppKit

/// The traces of three fingers that swipe up.
enum MenuIcon {
  /// From the left, in points from the top left corner.
  static let strokes = [
    NSRect(x: 3, y: 4.5, width: 3, height: 11),
    NSRect(x: 8, y: 2, width: 3, height: 11),
    NSRect(x: 13, y: 4.5, width: 3, height: 11),
  ]

  @MainActor static let image: NSImage = {
    let image = NSImage(size: NSSize(width: 19, height: 18), flipped: true) { _ in
      for stroke in strokes {
        NSBezierPath(roundedRect: stroke, xRadius: 1.5, yRadius: 1.5).fill()
      }
      return true
    }
    // macOS colours it to fit the menu bar.
    image.isTemplate = true
    return image
  }()
}
