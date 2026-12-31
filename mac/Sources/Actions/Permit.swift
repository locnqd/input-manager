/// Says whether an action may still do something. It is asked right before the
/// action starts, and again after everything that can take long.
struct Permit: Sendable {
  /// How old a gesture may be when its action does something.
  ///
  /// The slowest ordinary case is an action behind a search that finds nothing
  /// selected: 195 ms for the search, and then the look for a link, which is
  /// over within a few 100 ms. Behind two such searches it is less than twice
  /// that, because the gestures take their time too. After a whole second the
  /// user has seen that nothing happened, and may be in another window.
  static let mostAgeMs = 1000.0

  /// Nothing was switched off since the gesture.
  let isCurrent: @Sendable () -> Bool
  let isInTime: @Sendable () -> Bool

  var mayStart: Bool { isCurrent() && isInTime() }
}
