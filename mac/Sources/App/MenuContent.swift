import Actions
import Host

/// What the user can do in the menu.
enum MenuCommand: Equatable {
  case setEnabled(Bool)
  case setModule(String, isOn: Bool)
  case openPrivacySettings
  case allowClipboard
  case quit
}

/// The lines of the menu, from top to bottom.
struct MenuContent: Equatable {
  enum Line: Equatable {
    /// A tick is shown if `isOn` is true.
    case button(String, isOn: Bool = false, MenuCommand)
    case text(String)
    case separator
  }

  var lines: [Line]
  /// The icon is pale while no gesture can work.
  var isActive: Bool

  init(
    isEnabled: Bool, hasPermission: Bool, searchProblem: SearchProblem? = nil,
    modules: [HostStatus.Module], scrollProblem: ModuleProblem? = nil
  ) {
    lines = [.button("Enabled", isOn: isEnabled, .setEnabled(!isEnabled)), .separator]
    if !hasPermission {
      lines += [
        .text("Input Manager may not press keys yet."),
        .text("Turn it on in Privacy & Security, under"),
        .text("“System & App Protection Override”."),
        .button("Open Privacy & Security…", .openPrivacySettings),
        .separator,
      ]
    }
    if let searchProblem { lines += Self.lines(about: searchProblem) + [.separator] }
    for module in modules {
      let runs = module.isOn && module.problem == nil
      lines.append(.button(module.title, isOn: runs, .setModule(module.id, isOn: !runs)))
      if let problem = module.problem { lines.append(.text("  \(problem.message)")) }
    }
    if let scrollProblem {
      lines += [
        .separator,
        .text("Scrolling is left as it is:"),
        .text("\(scrollProblem.message)."),
        .text("Turn Enabled off and on to try again."),
      ]
    }
    lines += [.separator, .button("Quit Input Manager", .quit)]
    isActive =
      isEnabled && hasPermission && modules.contains { $0.isOn && $0.problem == nil }
  }

  private static func lines(about problem: SearchProblem) -> [Line] {
    switch problem {
    case .clipboardNotAllowed:
      [
        .text("Search needs to read the clipboard, and macOS does not allow it."),
        .button("Allow Reading the Clipboard…", .allowClipboard),
      ]
    case .clipboardNotComplete:
      [
        .text("The last search did nothing, to protect the clipboard."),
        .text("Copy something else, then search again."),
      ]
    }
  }
}
