import Actions
import Foundation
import SettingsStorage

import struct Host.HostStatus
import struct Host.ModuleProblem

/// What the user can do in the panel.
enum PanelCommand: Equatable {
  case setEnabled(Bool)
  case setModule(String, isOn: Bool)
  case tryModuleAgain(String)
  case tryScrollingAgain
  case openPrivacySettings
  case allowClipboard
  case saveAnyway
  case showSettingsFile
  case hideStartNews
  case openSettings
  /// The settings window, at the page of this module.
  case openPage(String)
  case quit
}

/// What the user should know about this start, once.
enum StartNews: Equatable {
  /// `found` says what was taken over from MacGesture.
  case tookOver(found: [String], wasEnabled: Bool)
  case keptBrokenFile(name: String)
}

/// Everything that the panel says, without its looks.
struct PanelContent: Equatable {
  struct Module: Equatable, Identifiable {
    var id: String
    var title: String
    /// The name of an SF Symbol.
    var symbol: String
    var isOn: Bool
    /// In plain words, such as "Running".
    var state: String
    var hasProblem = false
    /// What can be done about it.
    var button: Notice.Button?
  }

  struct Notice: Equatable, Identifiable {
    struct Button: Equatable {
      var title: String
      var command: PanelCommand
      init(_ title: String, _ command: PanelCommand) {
        self.title = title
        self.command = command
      }
    }

    var text: String
    var buttons: [Button] = []
    var isWarning = true
    var id: String { text }
  }

  var isEnabled: Bool
  var notices: [Notice]
  var modules: [Module]
  /// The icon is pale while no gesture can work.
  var isActive: Bool

  init(
    isEnabled: Bool, hasPermission: Bool, isAsleep: Bool = false,
    searchProblem: SearchProblem? = nil,
    modules: [HostStatus.Module], scrollProblem: ModuleProblem? = nil,
    startNews: StartNews? = nil, fileNotice: Notice? = nil,
    symbols: [String: String] = [:]
  ) {
    self.isEnabled = isEnabled
    self.modules = modules.map {
      Module(
        $0, symbol: symbols[$0.id] ?? "gearshape", isEnabled: isEnabled,
        hasPermission: hasPermission, isAsleep: isAsleep,
        isScrollingLeft: scrollProblem != nil)
    }
    notices = []
    if !hasPermission { notices.append(.permission) }
    if let startNews { notices.append(Notice(startNews)) }
    if let fileNotice { notices.append(fileNotice) }
    if let searchProblem { notices.append(Notice(searchProblem)) }
    // Without the permission all is off, and its notice says what to do.
    if let scrollProblem, isEnabled, hasPermission {
      notices.append(Notice(scrolling: scrollProblem))
    }
    isActive =
      isEnabled && hasPermission && !isAsleep
      && modules.contains { $0.isOn && $0.problem == nil }
  }
}

extension PanelContent.Module {
  fileprivate init(
    _ module: HostStatus.Module, symbol: String, isEnabled: Bool, hasPermission: Bool,
    isAsleep: Bool, isScrollingLeft: Bool
  ) {
    self.init(
      id: module.id, title: module.title, symbol: symbol, isOn: module.isOn, state: "Running")
    let runs = module.isOn && isEnabled && hasPermission
    if !runs, let trouble = module.trouble {
      // It tries again by itself.
      state = trouble.message
      hasProblem = true
    } else if !module.isOn {
      state = "Off"
    } else if !isEnabled {
      state = "Off, because Input Manager is off"
    } else if !hasPermission {
      state = "Needs permission"
    } else if let problem = module.problem ?? (isAsleep ? nil : module.trouble) {
      state = problem.message
      hasProblem = true
      button =
        problem.isSolvedOnPage
        ? .init("Open Settings…", .openPage(module.id))
        : .init("Try Again", .tryModuleAgain(module.id))
    } else if isAsleep {
      state = "Paused while the Mac sleeps"
    } else if isScrollingLeft, module.changesScrolling {
      state = "Running, but cannot change scrolling"
    }
  }
}

extension PanelContent.Notice {
  fileprivate static let permission = Self(
    text: """
      Input Manager may not press keys yet. Turn it on in Privacy & Security, under \
      “System & App Protection Override”.
      """,
    buttons: [Button("Open Privacy & Security…", .openPrivacySettings)])

  fileprivate init(_ news: StartNews) {
    let ok = Button("OK", .hideStartNews)
    switch news {
    case .tookOver(let found, let wasEnabled):
      let list = found.formatted(.list(type: .and).locale(Locale(identifier: "en")))
      var text = """
        Your settings from MacGesture are taken over: \(list). \
        Quit MacGesture, or each gesture acts twice. It opens again when you log in, so remove \
        it in System Settings too, under Login Items.
        """
      if !wasEnabled {
        text += " It was switched off, so Input Manager is off too. Turn it on above."
      }
      self.init(text: text, buttons: [ok], isWarning: false)
    case .keptBrokenFile(let name):
      self.init(
        text: """
          The settings file was damaged, so all settings are back to their defaults. The damaged \
          file is kept as “\(name)”.
          """,
        buttons: [Button("Show in Finder", .showSettingsFile), ok])
    }
  }

  init(_ trouble: SettingsKeeper.Trouble) {
    let show = Button("Show in Finder", .showSettingsFile)
    let keepsOld = "“Start a New File” keeps the old one under a name with the date."
    switch trouble {
    case .newerFile:
      self.init(
        text: """
          A newer version of Input Manager wrote the settings file, so it is left alone. Update \
          Input Manager to use it. Until then, the settings that you see here count, and what \
          you change lasts until you quit. \(keepsOld)
          """,
        buttons: [Button("Start a New File", .saveAnyway), show])
    case .brokenFile:
      self.init(
        text: """
          Somebody changed the settings file, and now it cannot be read. It is left alone. Once \
          it is in order, it counts at once. Until then, the settings that you see here count, \
          and what you change lasts until you quit. \(keepsOld)
          """,
        buttons: [Button("Start a New File", .saveAnyway), show])
    case .cannotRead(let reason):
      self.init(
        text: """
          The settings file cannot be used, so it is left alone: \(reason). The settings that \
          you see here count, and what you change lasts until you quit. \(keepsOld)
          """,
        buttons: [Button("Start a New File", .saveAnyway), show])
    case .cannotSave(let reason):
      self.init(
        text: "Your settings are not saved: \(reason). They last until you quit.",
        buttons: [Button("Save Again", .saveAnyway), show])
    }
  }

  /// The good entries count, and the file stays in use.
  init(unusable: [String]) {
    let most = unusable.count > 5 ? 4 : 5
    var names = unusable.prefix(most).map { "“\($0)”" }
    if unusable.count > most { names.append("\(unusable.count - most) more") }
    let list = names.formatted(.list(type: .and).locale(Locale(identifier: "en")))
    self.init(
      text: """
        The settings file has entries that Input Manager cannot use: \(list). The default or \
        the nearest number allowed counts instead, and an unknown action, \
        shortcut or key does nothing. Before the app replaces such an entry, it keeps a copy of the file.
        """,
      buttons: [Button("Show in Finder", .showSettingsFile)])
  }

  fileprivate init(_ problem: SearchProblem) {
    switch problem {
    case .clipboardNotAllowed:
      self.init(
        text: "Search needs to read the clipboard, and macOS does not allow it.",
        buttons: [Button("Allow Reading the Clipboard…", .allowClipboard)])
    case .clipboardNotComplete:
      self.init(
        text: """
          The last search did nothing, to protect the clipboard. Copy something else, then \
          search again.
          """)
    case .tookTooLong:
      self.init(text: "Something held up the last search, so it did nothing. Search again.")
    }
  }

  fileprivate init(scrolling problem: ModuleProblem) {
    self.init(
      text: "Scrolling is left as it is: \(problem.message).",
      buttons: [Button("Try Again", .tryScrollingAgain)])
  }
}
