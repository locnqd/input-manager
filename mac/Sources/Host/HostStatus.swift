/// What the panel shows.
public struct HostStatus: Equatable, Sendable {
  public struct Module: Equatable, Sendable {
    public var id: String
    public var title: String
    /// What the user chose. A module only runs while the Host is enabled too.
    public var isOn: Bool
    /// Set if the Host had to switch the module off.
    public var problem: ModuleProblem?
    /// Set if it runs, but not all of it works, or if it could not undo all when it
    /// was switched off.
    public var trouble: ModuleProblem?
    /// It runs, and holds back or turns scrolling.
    public var changesScrolling: Bool

    public init(
      id: String, title: String, isOn: Bool, problem: ModuleProblem? = nil,
      trouble: ModuleProblem? = nil, changesScrolling: Bool = false
    ) {
      self.id = id
      self.title = title
      self.isOn = isOn
      self.problem = problem
      self.trouble = trouble
      self.changesScrolling = changesScrolling
    }
  }

  public var isEnabled: Bool
  public var modules: [Module]
  /// Set if scrolling cannot be changed. The modules go on without it.
  public var scrollProblem: ModuleProblem?

  public init(isEnabled: Bool, modules: [Module], scrollProblem: ModuleProblem? = nil) {
    self.isEnabled = isEnabled
    self.modules = modules
    self.scrollProblem = scrollProblem
  }
}
