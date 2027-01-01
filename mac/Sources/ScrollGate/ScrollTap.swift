/// The place where scroll events come by: that of macOS, or a made-up one.
public protocol ScrollTap: Sendable {
  /// Whether the user still allows the app to change events.
  var isAllowed: Bool { get }

  /// From now on calls `ScrollWatcher.callback` with this watcher. False if
  /// that is not allowed.
  func open(for watcher: ScrollWatcher) -> Bool

  /// After macOS switched it off. False if it stays off.
  func switchOn() -> Bool

  /// Scrolling is free when this returns. May be called from the callback.
  func close()
}
