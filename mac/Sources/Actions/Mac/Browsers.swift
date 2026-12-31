extension FrontApp.Kind {
  /// Browsers built on Chromium need to be asked before they show their links.
  static func of(bundleID: String?, name: String?) -> Self {
    let id = bundleID?.lowercased() ?? ""
    let chromium = [
      "chrome", "chromium", "com.microsoft.edgemac", "com.brave.", "company.thebrowser.",
      "com.vivaldi.", "com.operasoftware.",
    ]
    if chromium.contains(where: id.contains) { return .chromium }
    if id.hasPrefix("com.apple.safari") || id.hasPrefix("org.mozilla.") { return .otherBrowser }

    // Browsers made from another one often keep its name.
    let names: Set = [
      "safari", "chrome", "chromium", "arc", "edge", "brave", "firefox", "opera", "vivaldi",
    ]
    let words = (name ?? "").lowercased().split { !$0.isLetter }
    return words.contains { names.contains(String($0)) } ? .otherBrowser : .noBrowser
  }
}
