import Foundation

extension FrontApp {
  init(processID: pid_t, bundleURL: URL?, bundleID: String?, name: String?) {
    let id = bundleID?.lowercased() ?? ""
    self.init(
      processID: processID, bundleURL: bundleURL,
      isBrowser: Self.isBrowser(id: id) || Self.isNamedAsBrowser(name ?? ""),
      isChromium: Self.isChromium(id: id))
  }

  private static let chromium = [
    "chrome", "chromium", "com.microsoft.edgemac", "com.brave.", "company.thebrowser.",
    "com.vivaldi.", "com.operasoftware.",
  ]

  private static func isChromium(id: String) -> Bool {
    chromium.contains(where: id.contains)
  }

  private static func isBrowser(id: String) -> Bool {
    // A web page installed as an app, such as "com.google.Chrome.app.abc". Its
    // links go to the default browser.
    guard !id.contains(".app.") else { return false }
    return isChromium(id: id) || id.hasPrefix("com.apple.safari") || id.hasPrefix("org.mozilla.")
  }

  /// Browsers made from another one often keep its name.
  private static func isNamedAsBrowser(_ name: String) -> Bool {
    let names: Set = [
      "safari", "chrome", "chromium", "arc", "edge", "brave", "firefox", "opera", "vivaldi",
    ]
    return name.lowercased().split { !$0.isLetter }.contains { names.contains(String($0)) }
  }
}
