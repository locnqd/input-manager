import Foundation

/// How the app was started.
struct LaunchOptions: Equatable {
  var settingsFolder = URL.applicationSupportDirectory.appending(path: "input-manager")
  /// A trial leaves the settings of the user alone, takes nothing over from
  /// MacGesture and does not open at login.
  var isTrial = false

  /// `--settings-folder FOLDER` starts a trial.
  init(_ arguments: [String]) {
    guard let index = arguments.firstIndex(of: "--settings-folder"),
      arguments.indices.contains(index + 1)
    else { return }
    settingsFolder = URL(filePath: arguments[index + 1], directoryHint: .isDirectory)
    isTrial = true
  }
}
