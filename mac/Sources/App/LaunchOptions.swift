import Foundation

/// How the app was started.
struct LaunchOptions: Equatable {
  struct NoFolder: Error {}

  var settingsFolder = URL.applicationSupportDirectory.appending(path: "input-manager")
  /// A trial leaves the settings of the user alone, takes nothing over from
  /// MacGesture and does not open at login.
  var isTrial = false

  #if DEBUG
    /// `--core-fails-after REPORTS` shows what happens when the core fails.
    var coreFailsAfterReports: Int?
  #endif

  /// `--settings-folder FOLDER` starts a trial. Without a folder it must not
  /// fall back to the settings of the user.
  init(_ arguments: [String]) throws(NoFolder) {
    #if DEBUG
      if let index = arguments.firstIndex(of: "--core-fails-after") {
        coreFailsAfterReports = arguments.dropFirst(index + 1).first.flatMap(Int.init)
      }
    #endif
    guard let index = arguments.firstIndex(where: { $0.hasPrefix("--settings-folder") }) else {
      return
    }
    let folder = arguments.dropFirst(index + 1).first ?? ""
    guard arguments[index] == "--settings-folder", !folder.isEmpty, !folder.hasPrefix("-") else {
      throw NoFolder()
    }
    settingsFolder = URL(filePath: folder, directoryHint: .isDirectory)
    isTrial = true
  }
}
