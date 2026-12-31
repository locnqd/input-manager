/// Why a search did nothing at all. In both cases the clipboard was not touched.
public enum SearchProblem: Equatable, Sendable {
  /// macOS does not let the app read the clipboard, or would ask first.
  case clipboardNotAllowed
  /// Something on the clipboard cannot be read, and would be lost.
  case clipboardNotComplete
}
