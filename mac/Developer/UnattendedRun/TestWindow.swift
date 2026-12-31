import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// The one window that keys may go to: an empty file, opened in TextEdit.
struct TestWindow: Sendable {
  private static let textEdit = "com.apple.TextEdit"

  let file: URL

  /// Why no key may be pressed now. Nil if all is well.
  func obstacle() -> String? {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
    guard session["kCGSSessionOnConsoleKey"] as? Bool == true else {
      return "nobody is logged in at the screen"
    }
    guard session["CGSSessionScreenIsLocked"] as? Bool != true else {
      return "the screen is locked"
    }
    guard !IsSecureEventInputEnabled() else { return "a password field is open" }
    guard let app = NSWorkspace.shared.frontmostApplication,
      app.bundleIdentifier == Self.textEdit
    else { return "TextEdit is not in front" }
    let element = AXUIElementCreateApplication(app.processIdentifier)
    guard let focused = Self.element(kAXFocusedWindowAttribute, of: element),
      let address = Self.value(kAXDocumentAttribute, of: focused) as? String,
      URL(string: address)?.resolvingSymlinksInPath() == file.resolvingSymlinksInPath()
    else { return "the test window is not in front" }
    // The keys go where the whole system says the focus is.
    guard
      let holder = Self.element(kAXFocusedUIElementAttribute, of: AXUIElementCreateSystemWide()),
      Self.processID(of: holder) == app.processIdentifier
    else { return "the focus is somewhere else" }
    return nil
  }

  /// What stands in the window.
  var text: String? {
    guard let app = Self.running,
      let window = Self.element(
        kAXFocusedWindowAttribute, of: AXUIElementCreateApplication(app.processIdentifier))
    else { return nil }
    let areas = (Self.value(kAXChildrenAttribute, of: window) as? [AXUIElement] ?? [])
      .flatMap { Self.value(kAXChildrenAttribute, of: $0) as? [AXUIElement] ?? [] }
    let texts = areas.filter { Self.value(kAXRoleAttribute, of: $0) as? String == "AXTextArea" }
    return texts.first.flatMap { Self.value(kAXValueAttribute, of: $0) as? String }
  }

  static var running: NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: textEdit).first
  }

  /// Opens the window. Nil if TextEdit already runs: it may hold somebody's
  /// document.
  static func open() async throws -> TestWindow? {
    guard running == nil,
      let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: textEdit)
    else { return nil }
    let file = FileManager.default.temporaryDirectory
      .appending(path: "input-manager-test-\(UUID().uuidString).txt")
    try Data().write(to: file)
    try await NSWorkspace.shared.open(
      [file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    return TestWindow(file: file)
  }

  /// Quits TextEdit if the test window is its only one, and deletes the file.
  func close() {
    if let app = Self.running, windowCount(of: app) == 1 {
      app.terminate()
      // It writes the file once more on its way out.
      let deadline = Date.now + 5
      while !app.isTerminated, Date.now < deadline { Thread.sleep(forTimeInterval: 0.05) }
    }
    try? FileManager.default.removeItem(at: file)
  }

  private func windowCount(of app: NSRunningApplication) -> Int? {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    return (Self.value(kAXWindowsAttribute, of: element) as? [AXUIElement])?.count
  }

  private static func value(_ attribute: String, of element: AXUIElement) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return value
  }

  private static func element(_ attribute: String, of element: AXUIElement) -> AXUIElement? {
    guard let value = value(attribute, of: element), CFGetTypeID(value) == AXUIElementGetTypeID()
    else { return nil }
    return (value as! AXUIElement)
  }

  private static func processID(of element: AXUIElement) -> pid_t? {
    var id: pid_t = 0
    return AXUIElementGetPid(element, &id) == .success ? id : nil
  }
}
