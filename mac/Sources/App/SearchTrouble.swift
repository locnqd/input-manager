import Actions

/// Why searches do nothing right now, and what the user was already told.
struct SearchTrouble {
  private(set) var problem: SearchProblem?
  private var told: Set<SearchProblem> = []

  /// True if the user has to be told: once for each problem, then the menu is
  /// enough.
  mutating func searchEnded(_ problem: SearchProblem?) -> Bool {
    self.problem = problem
    guard let problem else { return false }
    return told.insert(problem).inserted
  }
}

extension SearchProblem {
  var explanation: String {
    switch self {
    case .clipboardNotAllowed:
      """
      Your search did nothing. To find out what you selected, Input Manager has to copy it \
      and then put your clipboard back. macOS does not let it read the clipboard yet. \
      Click this icon to allow it.
      """
    case .clipboardNotComplete:
      """
      Your search did nothing. To find out what you selected, Input Manager has to copy it \
      and then put your clipboard back. Something on your clipboard cannot be put back, so it \
      was left alone. Copy something else, then search again.
      """
    case .tookTooLong:
      """
      Your search did nothing. Something held it up for more than a second, such as an app that \
      did not answer, and by then you might have been doing something else. Search again.
      """
    }
  }
}
