import InputCore

/// The one place where scrolling can be changed. All scrolling of the Mac goes
/// through it while it is open, so none of its functions waits for anything.
/// Only the Host uses it: modules say what they need, and never see it.
public protocol ScrollGating: AnyObject, Sendable {
  /// `tell` may be called from any thread.
  func open(telling tell: @escaping @Sendable (ScrollGateNews) -> Void) throws(ModuleProblem)
  func close()

  /// Holds back this kind of scrolling. It is free again at `untilMs`, by the
  /// clock of the Host, even if nobody says so.
  func hold(_ block: ScrollBlock, untilMs: Double)

  /// Whether the wheel of a mouse scrolls the other way round.
  func turnWheel(_ isTurned: Bool)
}

public enum ScrollGateNews: Sendable {
  /// macOS had switched the gate off because it was too slow, or for a reason
  /// of its own. It works again. `count` is how often that happened lately.
  case switchedOnAgain(count: Int)
  /// That happened too often. Scrolling is untouched from now on.
  case gaveUp(ModuleProblem)
}
