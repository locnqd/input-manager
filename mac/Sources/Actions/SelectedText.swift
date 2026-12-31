import Foundation

/// Reads what the user selected. The only way that works in every app is to
/// copy it, so the clipboard is borrowed and given back.
struct SelectedText {
  /// How long an app may take to copy.
  static let patienceMs = 180.0
  static let lookEveryMs = 5.0

  let desktop: any Desktop
  let press: (Shortcut) -> Void

  /// Nil if nothing is selected, or if the app does not answer in time. A copy
  /// that arrives even later stays on the clipboard.
  func read() -> String? {
    let clipboard = desktop.clipboard
    let (saved, countBefore) = save(clipboard)
    press(.copy)

    let deadline = desktop.nowMs + Self.patienceMs
    // Apps empty the clipboard first and fill it a moment later.
    while clipboard.changeCount == countBefore || clipboard.isEmpty {
      guard desktop.nowMs < deadline else { break }
      desktop.sleep(ms: Self.lookEveryMs)
    }
    let countAfter = clipboard.changeCount
    guard countAfter != countBefore else { return nil }
    let text = clipboard.text

    // If somebody copied in the meantime, theirs is what the user wants now.
    if clipboard.changeCount == countAfter { clipboard.replace(with: saved) }
    let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
  }

  /// Large contents take a moment to read, and the user may copy meanwhile.
  private func save(_ clipboard: any Clipboard) -> (ClipboardContents, changeCount: Int) {
    var count = clipboard.changeCount
    var contents = clipboard.contents()
    while clipboard.changeCount != count {
      count = clipboard.changeCount
      contents = clipboard.contents()
    }
    return (contents, count)
  }
}
