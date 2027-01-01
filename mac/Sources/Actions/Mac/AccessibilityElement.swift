import ApplicationServices

/// How long the app waits for another app that does not answer, each time it
/// asks something about its windows.
public enum AnswerLimit {
  static let seconds: Float = 0.2

  /// Set for every question of this process: a limit on one element does not
  /// hold for its parents and children. True if macOS took it.
  public static let isSet =
    AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds) == .success
}

/// A part of another app's window, as macOS describes it to assistive tools.
struct AccessibilityElement: ScreenElement {
  let element: AXUIElement

  static func app(_ processID: pid_t) -> Self {
    _ = AnswerLimit.isSet
    return Self(element: AXUIElementCreateApplication(processID))
  }

  static func wholeScreen() -> Self {
    _ = AnswerLimit.isSet
    return Self(element: AXUIElementCreateSystemWide())
  }

  func hit(at point: CGPoint) -> Self? {
    var hit: AXUIElement?
    let result = AXUIElementCopyElementAtPosition(
      element, Float(point.x), Float(point.y), &hit)
    return result == .success ? hit.map(Self.init) : nil
  }

  var role: String { value(kAXRoleAttribute) as? String ?? "" }
  var parent: Self? { value(kAXParentAttribute).flatMap(Self.init(value:)) }

  var children: [Self] {
    (value(kAXChildrenAttribute) as? [AnyObject] ?? []).compactMap(Self.init(value:))
  }

  /// The window that this is a part of. A browser may draw a page in a second
  /// process, but the window belongs to the first.
  var window: Self? { value(kAXWindowAttribute).flatMap(Self.init(value:)) }

  var processID: pid_t? {
    var id: pid_t = 0
    return AXUIElementGetPid(element, &id) == .success ? id : nil
  }

  var url: URL? {
    switch value(kAXURLAttribute) {
    case let url as URL: url
    case let text as String: URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
    default: nil
    }
  }

  var frame: CGRect? {
    var frame = CGRect.zero
    guard let position = value(kAXPositionAttribute), let size = value(kAXSizeAttribute),
      CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
      AXValueGetValue(position as! AXValue, .cgPoint, &frame.origin),
      AXValueGetValue(size as! AXValue, .cgSize, &frame.size)
    else { return nil }
    return frame
  }

  func turnOn(_ attribute: String) {
    AXUIElementSetAttributeValue(element, attribute as CFString, kCFBooleanTrue)
  }

  private func value(_ attribute: String) -> AnyObject? {
    var value: CFTypeRef?
    let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return result == .success ? value : nil
  }
}

extension AccessibilityElement {
  private init?(value: AnyObject) {
    guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    self.init(element: value as! AXUIElement)
  }
}
