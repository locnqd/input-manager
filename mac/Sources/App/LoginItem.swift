import Foundation
import ServiceManagement

/// Whether macOS opens the app when the user logs in.
enum LoginState: Equatable {
  case on
  case off
  /// The user switched it off in System Settings, and only that is the place to
  /// switch it on again.
  case offInSystemSettings
  /// Only an app in the folder Applications opens at login. A trial build never
  /// registers itself.
  case notHere
}

@MainActor
protocol LoginItem {
  var state: LoginState { get }
  func turn(on: Bool) throws
}

struct MacLoginItem: LoginItem {
  let isTrial: Bool
  var app = Bundle.main.bundleURL

  private var isHere: Bool { !isTrial && app.path.hasPrefix("/Applications/") }

  var state: LoginState {
    guard isHere else { return .notHere }
    return switch SMAppService.mainApp.status {
    case .enabled: .on
    case .requiresApproval: .offInSystemSettings
    default: .off
    }
  }

  func turn(on: Bool) throws {
    guard isHere else { return }
    if on {
      try SMAppService.mainApp.register()
    } else {
      try SMAppService.mainApp.unregister()
    }
  }
}
