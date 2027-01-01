import Foundation

/// How the app was started.
struct LaunchOptions: Equatable {
  struct Mistake: Error, Equatable { var message: String }

  var settingsFolder = URL.applicationSupportDirectory.appending(path: "input-manager")
  /// A trial leaves the settings of the user alone, takes nothing over from
  /// MacGesture and does not open at login.
  var isTrial = false

  #if DEBUG
    /// `--core-fails-after REPORTS` shows what happens when the core fails.
    var coreFailsAfterReports: Int?
  #endif

  /// `--settings-folder FOLDER` starts a trial. Nothing that was mistyped may
  /// fall back to the settings of the user.
  init(_ arguments: [String]) throws(Mistake) {
    var rest = arguments.dropFirst()
    while let argument = rest.popFirst() {
      #if DEBUG
        if argument == "--core-fails-after" {
          coreFailsAfterReports = rest.popFirst().flatMap(Int.init)
          continue
        }
      #endif
      if argument == "--settings-folder" {
        guard let folder = rest.popFirst(), !folder.isEmpty, !folder.hasPrefix("-") else {
          throw Mistake(message: "Name the folder: --settings-folder FOLDER")
        }
        settingsFolder = URL(filePath: folder, directoryHint: .isDirectory)
        isTrial = true
      } else if Self.isOfMacOS(argument) {
        if rest.first?.hasPrefix("-") == false { rest.removeFirst() }
      } else {
        throw Mistake(
          message: "“\(argument)” is not known. There is only --settings-folder FOLDER")
      }
    }
  }

  /// Such as `-psn_0_12345` or `-AppleLanguages (en)`: one hyphen in front, and
  /// none within. A value may follow.
  private static func isOfMacOS(_ argument: String) -> Bool {
    argument.hasPrefix("-") && !argument.dropFirst().contains("-")
  }
}
