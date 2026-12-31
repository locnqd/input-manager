import Actions
import AppKit

/// Holds what the user had on the clipboard while the run uses it.
struct ClipboardKeeper {
  private static let clipboard = MacClipboard()

  private let saved: ClipboardContents

  /// Nil, with the clipboard untouched, if macOS would ask the user first or if
  /// not everything could be given back.
  init?() {
    // Reading it could open a dialog of macOS.
    guard NSPasteboard.general.accessBehavior == .alwaysAllow else { return nil }
    let types = (NSPasteboard.general.pasteboardItems ?? []).map(\.types.count)
    saved = Self.clipboard.contents()
    guard saved.items.map(\.count) == types else { return nil }

    // First try it with a clipboard that nobody sees.
    let trial = NSPasteboard.withUniqueName()
    defer { trial.releaseGlobally() }
    MacClipboard(name: trial.name).replace(with: saved)
    guard saved.isIn(MacClipboard(name: trial.name)) else { return nil }
  }

  /// `typed` is what the run itself copied. Anything else is newer and
  /// somebody's own, so it stays. Says how it ended, without any contents.
  func giveBack(unlessNewerThan typed: String) -> String {
    let isUntouched = saved.isIn(Self.clipboard)
    guard !isUntouched else { return "unchanged" }
    guard Self.clipboard.text == typed else { return "left alone, somebody copied something new" }
    Self.clipboard.replace(with: saved)
    return saved.isIn(Self.clipboard) ? "given back completely" : "NOT GIVEN BACK COMPLETELY"
  }
}

extension ClipboardContents {
  /// macOS may add forms of its own, but none may be missing.
  func isIn(_ clipboard: some Clipboard) -> Bool {
    let there = clipboard.contents().items
    return there.count == items.count
      && zip(items, there).allSatisfy { mine, there in mine.allSatisfy(there.contains) }
  }
}
