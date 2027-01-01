import CInputCore

/// Something the app has to do now. `core/src/command.rs` explains each one.
public enum Command: Equatable, Sendable {
  case run(Action, Gesture)
  /// Ends by itself after so long, whatever else happens.
  case blockScroll(ScrollBlock, atMostMs: Double)
  /// Replaces the wish before it: one timer is enough.
  case wake(afterMs: Double)
  case touchDataUnusable
}

/// What the fingers did.
public enum Gesture: Hashable, Sendable {
  case tap(fingers: Int, count: Int)
  case swipe(fingers: Int, isUp: Bool)
}

public enum ScrollBlock: Sendable {
  case nothing, momentum, everything
}

/// What a gesture is set to do.
public typealias Action = InputCoreAction

extension Action {
  public static let none = INPUT_CORE_ACTION_NONE
  public static let middleClick = INPUT_CORE_ACTION_MIDDLE_CLICK
  public static let rightClick = INPUT_CORE_ACTION_RIGHT_CLICK
  public static let searchGoogle = INPUT_CORE_ACTION_SEARCH_GOOGLE
  public static let closeTab = INPUT_CORE_ACTION_CLOSE_TAB
  public static let newTab = INPUT_CORE_ACTION_NEW_TAB
  public static let reopenTab = INPUT_CORE_ACTION_REOPEN_TAB
  public static let refreshPage = INPUT_CORE_ACTION_REFRESH_PAGE
  public static let copy = INPUT_CORE_ACTION_COPY
  public static let paste = INPUT_CORE_ACTION_PASTE
  public static let undo = INPUT_CORE_ACTION_UNDO
  public static let missionControl = INPUT_CORE_ACTION_MISSION_CONTROL
  public static let appExpose = INPUT_CORE_ACTION_APP_EXPOSE
  public static let launchpad = INPUT_CORE_ACTION_LAUNCHPAD
  public static let spotlight = INPUT_CORE_ACTION_SPOTLIGHT
  public static let customShortcut = INPUT_CORE_ACTION_CUSTOM_SHORTCUT

  /// The name used in settings, such as "paste".
  public var name: String? {
    input_core_action_name(self).map { String(cString: $0) }
  }

  /// Every action that the core knows, "none" too.
  public static let all = Array(
    (0...Int32.max).lazy.map { Action(rawValue: $0) }.prefix { $0.name != nil })

  /// Nothing if no action has that name.
  public init?(named name: String) {
    guard let action = Self.all.first(where: { $0.name == name }) else { return nil }
    self = action
  }
}

extension Command {
  /// Nothing if this app does not know the command.
  init?(_ command: InputCoreCommand) {
    let fingers = Int(command.fingers)
    switch command.kind {
    case INPUT_CORE_RUN_TAP_ACTION:
      self = .run(command.action, .tap(fingers: fingers, count: Int(command.tap_count)))
    case INPUT_CORE_RUN_SWIPE_ACTION:
      self = .run(command.action, .swipe(fingers: fingers, isUp: command.swipe_is_up))
    case INPUT_CORE_BLOCK_SCROLL:
      guard let block = ScrollBlock(command.scroll_block) else { return nil }
      self = .blockScroll(block, atMostMs: command.block_at_most_ms)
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

extension Gesture: CustomStringConvertible {
  /// Such as "tap 4F x1" or "swipe 3F up", as `list-actions` writes it.
  public var description: String {
    switch self {
    case .tap(let fingers, let count): "tap \(fingers)F x\(count)"
    case .swipe(let fingers, let isUp): "swipe \(fingers)F \(isUp ? "up" : "down")"
    }
  }
}
