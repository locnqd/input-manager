import AppKit

/// A trackpad with three fingers on it.
enum MenuIcon {
  @MainActor static let image: NSImage = {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      let pad = NSBezierPath(
        roundedRect: NSRect(x: 1.5, y: 3.5, width: 15, height: 11), xRadius: 2.5, yRadius: 2.5)
      pad.lineWidth = 1.4
      pad.stroke()
      for (x, y) in [(5.0, 8.0), (9.0, 9.6), (13.0, 8.0)] {
        NSBezierPath(ovalIn: NSRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)).fill()
      }
      return true
    }
    // macOS colours it to fit the menu bar.
    image.isTemplate = true
    return image
  }()
}
