import CoreGraphics
import Foundation

/// A part of a window, as `LinkFinder` sees it.
protocol ScreenElement {
  var role: String { get }
  var url: URL? { get }
  var frame: CGRect? { get }
  var parent: Self? { get }
  var children: [Self] { get }
  var processID: pid_t? { get }
  func hit(at point: CGPoint) -> Self?
  func turnOn(_ attribute: String)
}

/// Finds the link at a point of an app's window. Every question to an app can
/// take long, so it is only asked as long as somebody wants the answer.
struct LinkFinder<Element: ScreenElement> {
  /// Apps answer with these when they do not say what exactly is there.
  private var vagueRoles: Set<String> {
    ["AXWebArea", "AXGroup", "AXScrollArea", "AXSplitGroup", "AXUnknown", ""]
  }
  private var mostParents: Int { 16 }
  private var deepestLink: Int { 40 }
  private var mostElements: Int { 10_000 }

  let processID: pid_t
  let isBrowser: Bool
  let isChromium: Bool
  let app: Element
  let wholeScreen: Element
  let isWanted: () -> Bool

  func link(at point: CGPoint) -> Link? {
    if isChromium { app.turnOn("AXManualAccessibility") }
    if let link = find(at: point) { return link }
    guard !isBrowser, isWanted() else { return nil }
    // Apps built from web pages hide their links until they are asked.
    app.turnOn("AXManualAccessibility")
    app.turnOn("AXEnhancedUserInterface")
    return find(at: point)
  }

  private func find(at point: CGPoint) -> Link? {
    guard let hit = app.hit(at: point) ?? hitOnScreen(at: point) else {
      return search(app, at: point)
    }
    if let link = around(hit, atMost: mostParents).first(where: \.isLink) {
      return Link(url: link.url ?? hit.url)
    }
    guard vagueRoles.contains(hit.role) else { return nil }
    return search(window(of: hit) ?? app, at: point)
  }

  /// Some apps show web pages through a second process.
  private func hitOnScreen(at point: CGPoint) -> Element? {
    guard isWanted() else { return nil }
    let hit = wholeScreen.hit(at: point)
    return hit.flatMap(window)?.processID == processID ? hit : nil
  }

  private func window(of element: Element) -> Element? {
    around(element, atMost: mostParents * 2).first { $0.role == "AXWindow" }
  }

  /// This element and everything around it, from the inside out.
  private func around(_ element: Element, atMost most: Int) -> some Sequence<Element> {
    sequence(first: element) { isWanted() ? $0.parent : nil }.prefix(most)
  }

  /// Looks through everything that covers the point.
  private func search(_ root: Element, at point: CGPoint) -> Link? {
    var waiting = [(element: root, depth: 0)]
    var seen = 0
    while seen < mostElements, isWanted(), let (element, depth) = waiting.popLast() {
      seen += 1
      if depth > 0, let frame = element.frame, !frame.isEmpty, !frame.contains(point) { continue }
      if element.isLink { return Link(url: element.url) }
      guard depth + 1 < deepestLink else { continue }
      waiting += element.children.reversed().map { ($0, depth + 1) }
    }
    return nil
  }
}

extension ScreenElement {
  fileprivate var isLink: Bool { role == "AXLink" }
}
