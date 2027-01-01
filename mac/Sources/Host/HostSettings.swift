import SettingsStorage

/// Everything that the user's choices decide, for one step from the old ones to
/// the new.
public struct HostSettings: Sendable {
  public var isEnabled: Bool
  /// By the id of the module. A module that is not named stays as it is.
  public var modulesOn: [String: Bool]
  public var sections: [String: SettingsSection]
  public var makeCore: @Sendable () throws -> any Recognizer
  /// Hands the action queue its part. It is called when no action can come
  /// from the old settings any more, and none yet from the new ones.
  public var changeActions: @Sendable () -> Void

  public init(
    isEnabled: Bool, modulesOn: [String: Bool] = [:], sections: [String: SettingsSection] = [:],
    makeCore: @escaping @Sendable () throws -> any Recognizer,
    changeActions: @escaping @Sendable () -> Void = {}
  ) {
    self.isEnabled = isEnabled
    self.modulesOn = modulesOn
    self.sections = sections
    self.makeCore = makeCore
    self.changeActions = changeActions
  }
}
