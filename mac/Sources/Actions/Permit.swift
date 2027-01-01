/// Says whether an action may still do something. It is asked right before the
/// action starts, and again after everything that can take long.
struct Permit: Sendable {
  /// Why an action has to be dropped.
  enum Refusal: String {
    case switchedOff = "switched off"
    case tooLate = "too late"
    case otherAppInFront = "another app is in front"
  }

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
  /// The app that was in front at the gesture is there now. Another one may have
  /// been there in between, such as a browser that opened a link in the
  /// background. A gesture made in that moment belongs to the browser.
  let isInSameApp: @Sendable () -> Bool

  var refusal: Refusal? {
    if !isCurrent() { return .switchedOff }
    if !isInTime() { return .tooLate }
    return isInSameApp() ? nil : .otherAppInFront
  }

  var mayStart: Bool { refusal == nil }
}
