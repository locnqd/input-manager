extension Settings {
  /// Whether the core will ever ask to hold back scrolling.
  public var mayHoldBackScrolling: Bool {
    block_scroll_during_swipes
      && [three_finger_swipes, four_finger_swipes].contains {
        $0.enabled && ($0.up != .none || $0.down != .none)
      }
  }
}
