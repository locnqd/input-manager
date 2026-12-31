import CInputCore

/// Something the app has to do now. `core/src/command.rs` explains each one.
public enum Command: Equatable {
  case runTapAction(Action, fingers: Int, count: Int)
  case runSwipeAction(Action, fingers: Int, isUp: Bool)
  case blockScroll(ScrollBlock)
  /// Replaces the wish before it: one timer is enough.
  case wake(afterMs: Double)
  case touchDataUnusable
}

public enum ScrollBlock {
  case nothing, momentum, everything
}

/// What a gesture is set to do, such as `INPUT_CORE_ACTION_PASTE`.
public typealias Action = InputCoreAction

extension Action {
  /// The name used in settings, such as "paste".
  public var name: String? {
    input_core_action_name(self).map { String(cString: $0) }
  }
}

extension Command {
  /// Nothing if this app does not know the command.
  init?(_ command: InputCoreCommand) {
    let fingers = Int(command.fingers)
    switch command.kind {
    case INPUT_CORE_RUN_TAP_ACTION:
      self = .runTapAction(command.action, fingers: fingers, count: Int(command.tap_count))
    case INPUT_CORE_RUN_SWIPE_ACTION:
      self = .runSwipeAction(command.action, fingers: fingers, isUp: command.swipe_is_up)
    case INPUT_CORE_BLOCK_SCROLL:
      guard let block = ScrollBlock(command.scroll_block) else { return nil }
      self = .blockScroll(block)
    case INPUT_CORE_WAKE_AFTER:
      self = .wake(afterMs: command.wake_after_ms)
    case INPUT_CORE_TOUCH_DATA_UNUSABLE:
      self = .touchDataUnusable
    default:
      return nil
    }
  }
}

extension ScrollBlock {
  fileprivate init?(_ block: InputCoreScrollBlock) {
    switch block {
    case INPUT_CORE_BLOCK_NOTHING: self = .nothing
    case INPUT_CORE_BLOCK_MOMENTUM: self = .momentum
    case INPUT_CORE_BLOCK_EVERYTHING: self = .everything
    default: return nil
    }
  }
}
