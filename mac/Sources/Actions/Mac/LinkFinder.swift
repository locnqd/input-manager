import CoreGraphics

/// Finds the link at a point of an app's window.
struct LinkFinder {
  /// Apps answer with these when they do not say what exactly is there.
  private static let vagueRoles: Set = [
    "AXWebArea", "AXGroup", "AXScrollArea", "AXSplitGroup", "AXUnknown", "",
  ]
  private static let mostParents = 16
  private static let deepestLink = 40
  private static let mostElements = 10_000

  let app: FrontApp

  func link(at point: CGPoint) -> Link? {
    let element = AccessibilityElement.app(app.processID)
    if app.kind == .chromium { element.turnOn("AXManualAccessibility") }
    if let link = find(at: point, in: element) { return link }
    guard app.kind == .noBrowser else { return nil }
    // Apps built from web pages hide their links until they are asked.
    element.turnOn("AXManualAccessibility")
    element.turnOn("AXEnhancedUserInterface")
    return find(at: point, in: element)
  }

  private func find(at point: CGPoint, in app: AccessibilityElement) -> Link? {
    guard let hit = app.hit(at: point) ?? hitOnScreen(at: point) else {
      return search(app, at: point)
    }
    if let link = hit.outwards(atMost: Self.mostParents).first(where: \.isLink) {
      return Link(url: link.url ?? hit.url)
    }
    guard Self.vagueRoles.contains(hit.role) else { return nil }
    return search(window(of: hit) ?? app, at: point)
  }

  /// Some apps show web pages through a second process.
  private func hitOnScreen(at point: CGPoint) -> AccessibilityElement? {
    let hit = AccessibilityElement.wholeScreen().hit(at: point)
    return hit.flatMap(window)?.processID == app.processID ? hit : nil
  }

  private func window(of element: AccessibilityElement) -> AccessibilityElement? {
    element.outwards(atMost: Self.mostParents * 2).first { $0.role == "AXWindow" }
  }

  /// Looks through everything that covers the point.
  private func search(_ root: AccessibilityElement, at point: CGPoint) -> Link? {
    var waiting = [(element: root, depth: 0)]
    var seen = 0
    while let (element, depth) = waiting.popLast(), seen < Self.mostElements {
      seen += 1
      if depth > 0, let frame = element.frame, !frame.isEmpty, !frame.contains(point) { continue }
      if element.isLink { return Link(url: element.url) }
      guard depth + 1 < Self.deepestLink else { continue }
      waiting += element.children.reversed().map { ($0, depth + 1) }
    }
    return nil
  }
}
