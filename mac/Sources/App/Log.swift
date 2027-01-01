import Foundation
import SettingsStorage
import os

private let logger = Logger(
  subsystem: Bundle.main.bundleIdentifier ?? "input-manager", category: "app")

/// Goes into the log of macOS, which keeps it for some days. Everybody who uses
/// this Mac as an administrator can read it, so nothing private may stand there.
let writeToLog: @Sendable (String) -> Void = { logger.notice("\($0, privacy: .public)") }

extension Bundle {
  var version: String {
    infoDictionary?["CFBundleShortVersionString"] as? String ?? "without a version"
  }
}

extension SettingsKeeper.Trouble {
  var forLog: String {
    switch self {
    case .newerFile: "a newer app wrote it, so it is left alone"
    case .brokenFile: "damaged, so it is left alone"
    case .cannotRead(let reason): "cannot be used: \(reason)"
    case .cannotSave(let reason): "cannot be saved: \(reason)"
    }
  }
}
