import Foundation

/// Reads what the user selected. The only way that works in every app is to
/// copy it, so the clipboard is borrowed and given back.
struct SelectedText {
  enum Selection: Equatable {
    case text(String)
    /// Nothing is selected, or the app did not answer in time. A copy that
    /// arrives even later stays on the clipboard.
    case nothing
    /// Nothing was tried.
    case outOfReach(SearchProblem)
    /// Nobody wants to know any more.
    case refused(Permit.Refusal)
  }

  /// How long an app may take to copy.
  static let patienceMs = 180.0
  static let lookEveryMs = 5.0

  let desktop: any Desktop
  let permit: Permit
  let press: (Shortcut) -> Void

  func read() -> Selection {
    let clipboard = desktop.clipboard
    guard clipboard.isReadable else { return .outOfReach(.clipboardNotAllowed) }
    guard let (saved, countBefore) = save(clipboard) else {
      return permit.refusal.map(Selection.refused) ?? .outOfReach(.clipboardNotComplete)
    }
    // Reading a large clipboard takes a moment.
    if let refusal = permit.refusal { return .refused(refusal) }
    press(.copy)

    let deadline = desktop.nowMs + Self.patienceMs
    // Apps empty the clipboard first and fill it a moment later.
    while clipboard.changeCount == countBefore || clipboard.isEmpty {
      guard desktop.nowMs < deadline else { break }
      desktop.sleep(ms: Self.lookEveryMs)
    }
    let countAfter = clipboard.changeCount
    guard countAfter != countBefore else { return .nothing }
    let text = clipboard.text

    // If somebody copied in the meantime, theirs is what the user wants now.
    if clipboard.changeCount == countAfter { clipboard.replace(with: saved) }
    let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? .nothing : .text(trimmed)
  }

  /// Nil if something on the clipboard could not be given back, or if it took
  /// too long. Large contents take a moment to read, and the user may copy
  /// meanwhile.
  private func save(_ clipboard: any Clipboard) -> (ClipboardContents, changeCount: Int)? {
    while true {
      let count = clipboard.changeCount
      let contents = clipboard.contents()
      if clipboard.changeCount == count { return contents.map { ($0, count) } }
      guard permit.mayStart else { return nil }
    }
  }
}
