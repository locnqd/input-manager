import InputCore

/// The actions as the user sees them, in groups that belong together.
public enum ActionMenu {
  public struct Group: Identifiable, Sendable {
    public let title: String
    public let actions: [Action]
    public var id: String { title }
  }

  public static let groups = [
    Group(
      title: "Browser",
      actions: [.searchGoogle, .newTab, .closeTab, .reopenTab, .refreshPage]),
    Group(title: "Editing", actions: [.copy, .paste, .undo]),
    Group(title: "Mouse", actions: [.middleClick, .rightClick]),
    Group(title: "macOS", actions: [.missionControl, .appExpose, .launchpad, .spotlight]),
  ]
}

extension Action {
  public var title: String {
    switch self {
    case .none: "Do Nothing"
    case .middleClick: "Middle Click"
    case .rightClick: "Right Click"
    case .searchGoogle: "Search Selected Text or Open Link"
    case .closeTab: "Close Tab"
    case .newTab: "New Tab"
    case .reopenTab: "Reopen Closed Tab"
    case .refreshPage: "Refresh Page"
    case .copy: "Copy"
    case .paste: "Paste"
    case .undo: "Undo"
    case .missionControl: "Mission Control"
    case .appExpose: "App Exposé"
    case .launchpad: "Launchpad"
    case .spotlight: "Spotlight"
    case .customShortcut: "Keyboard Shortcut"
    default: name ?? "Unknown"
    }
  }
}

extension Gesture {
  public var title: String {
    switch self {
    case .tap(let fingers, 1): "Tap with \(fingers) fingers"
    case .tap(let fingers, 2): "Double tap with \(fingers) fingers"
    case .tap(let fingers, _): "Triple tap with \(fingers) fingers"
    case .swipe(let fingers, let isUp): "Swipe \(isUp ? "up" : "down") with \(fingers) fingers"
    }
  }
}
