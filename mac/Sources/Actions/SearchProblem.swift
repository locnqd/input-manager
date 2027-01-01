/// Why a search did nothing at all.
public enum SearchProblem: Equatable, Sendable {
  /// The clipboard was not touched: macOS does not let the app read the clipboard, or would ask first.
  case clipboardNotAllowed
  /// The clipboard was not touched: something on it cannot be read, and would
  /// be lost.
  case clipboardNotComplete
  /// Something held it up for longer than an action may take.
  case tookTooLong
}
