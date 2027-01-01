import Actions
import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// The one window that keys may go to: an empty file, opened in TextEdit.
struct TestWindow: Sendable {
  private static let textEdit = "com.apple.TextEdit"

  let file: URL

  /// Why no key may be pressed now. Nil if all is well.
  func obstacle() -> String? {
    Self.obstacle(on: Self.screenObstacle, in: windowObstacle)
  }

  /// The same for scrolling, which goes to the window under the pointer.
  func obstacleToScrolling() -> String? {
    Self.obstacle(on: Self.screenObstacle) { windowObstacle() ?? Self.pointerObstacle() }
  }

  private static func pointerObstacle() -> String? {
    let desktop = MacDesktop()
    // It only answers for the app in front, which is TextEdit by now.
    return desktop.frontApp(at: desktop.pointer) == nil
      ? "the pointer is not on the test window" : nil
  }

  /// Asking TextEdit takes time, and the screen can be locked meanwhile. So the
  /// screen has the last word.
  static func obstacle(on screen: () -> String?, in window: () -> String?) -> String? {
    screen() ?? window() ?? screen()
  }

  private static func screenObstacle() -> String? {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
    guard session["kCGSSessionOnConsoleKey"] as? Bool == true else {
      return "nobody is logged in at the screen"
    }
    guard session["CGSSessionScreenIsLocked"] as? Bool != true else {
      return "the screen is locked"
    }
    guard !IsSecureEventInputEnabled() else { return "a password field is open" }
    return nil
  }

  private func windowObstacle() -> String? {
    guard let app = NSWorkspace.shared.frontmostApplication,
      app.bundleIdentifier == Self.textEdit
    else { return "TextEdit is not in front" }
    guard isInFront(of: app) else { return "the test window is not in front" }
    // The keys go where the whole system says the focus is.
    guard
      let holder = Self.element(kAXFocusedUIElementAttribute, of: AXUIElementCreateSystemWide()),
      Self.processID(of: holder) == app.processIdentifier
    else { return "the focus is somewhere else" }
    return nil
  }

  private func isInFront(of app: NSRunningApplication) -> Bool {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    return Self.element(kAXFocusedWindowAttribute, of: element)
      .map { isTestFile(Self.document(of: $0)) } ?? false
  }

  /// What stands in the window.
  var text: String? {
    guard let app = Self.running,
      let window = Self.element(
        kAXFocusedWindowAttribute, of: AXUIElementCreateApplication(app.processIdentifier))
    else { return nil }
    let areas = Self.children(of: window).flatMap(Self.children)
    let texts = areas.filter { Self.value(kAXRoleAttribute, of: $0) as? String == "AXTextArea" }
    return texts.first.flatMap { Self.value(kAXValueAttribute, of: $0) as? String }
  }

  /// The middle of the window on the screen.
  var middle: CGPoint? {
    guard let app = Self.running,
      let window = Self.element(
        kAXFocusedWindowAttribute, of: AXUIElementCreateApplication(app.processIdentifier)),
      let corner = Self.value(kAXPositionAttribute, of: window),
      let extent = Self.value(kAXSizeAttribute, of: window),
      CFGetTypeID(corner) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID()
    else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(corner as! AXValue, .cgPoint, &origin),
      AXValueGetValue(extent as! AXValue, .cgSize, &size)
    else { return nil }
    return CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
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
    if let app = Self.running {
      if isOnlyTestFile(Self.openDocuments(of: app)) {
        // Or TextEdit may ask whether to keep the changes, and stay.
        save(in: app)
        // Somebody may have opened a document meanwhile.
        if isOnlyTestFile(Self.openDocuments(of: app)) { app.terminate() }
        // It writes the file once more on its way out.
        Self.wait(atMostS: 4) { app.isTerminated }
      }
      if !app.isTerminated { print("TextEdit is still open. Please close the test window.") }
    }
    try? FileManager.default.removeItem(at: file)
  }

  private func save(in app: NSRunningApplication) {
    guard let text, text != saved, let save = Self.saveItem(of: app) else { return }
    // "Save" means the window in front, which may be another one by now.
    guard isInFront(of: app) else { return }
    AXUIElementPerformAction(save, kAXPressAction as CFString)
    Self.wait(atMostS: 2) { text == saved }
  }

  private var saved: String? { try? String(contentsOf: file, encoding: .utf8) }

  private static func wait(atMostS seconds: Double, until isDone: () -> Bool) {
    let deadline = Date.now + seconds
    while !isDone(), Date.now < deadline { Thread.sleep(forTimeInterval: 0.05) }
  }

  /// "Save" in the menus, whatever the language calls it.
  private static func saveItem(of app: NSRunningApplication) -> AXUIElement? {
    let bar = element(kAXMenuBarAttribute, of: AXUIElementCreateApplication(app.processIdentifier))
    let items = bar.map { children(of: $0).flatMap(children).flatMap(children) } ?? []
    return items.first {
      isSave(
        key: value(kAXMenuItemCmdCharAttribute, of: $0) as? String,
        modifiers: value(kAXMenuItemCmdModifiersAttribute, of: $0) as? Int)
    }
  }

  /// Zero stands for ⌘ alone. With others, S saves under another name.
  static func isSave(key: String?, modifiers: Int?) -> Bool { key == "S" && modifiers == 0 }

  private static func children(of element: AXUIElement) -> [AXUIElement] {
    value(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
  }

  /// One entry for each window, nil if it shows no file. Any other window may
  /// hold somebody's work.
  func isOnlyTestFile(_ documents: [URL?]) -> Bool {
    documents.count == 1 && isTestFile(documents[0])
  }

  private func isTestFile(_ document: URL?) -> Bool {
    document?.resolvingSymlinksInPath() == file.resolvingSymlinksInPath()
  }

  private static func openDocuments(of app: NSRunningApplication) -> [URL?] {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    let windows = value(kAXWindowsAttribute, of: element) as? [AXUIElement] ?? []
    return windows.map(document)
  }

  private static func document(of window: AXUIElement) -> URL? {
    (value(kAXDocumentAttribute, of: window) as? String).flatMap { URL(string: $0) }
  }

  private static func value(_ attribute: String, of element: AXUIElement) -> AnyObject? {
    // Without a limit, a TextEdit that hangs would hold up the run.
    guard AnswerLimit.isSet else { return nil }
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
