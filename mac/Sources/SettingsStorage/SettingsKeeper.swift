/// The settings in use, and how they stand with the file. A file that this app
/// does not understand is never replaced unless it is kept under another name.
public struct SettingsKeeper: Sendable {
  public enum Start: Equatable, Sendable {
    case usual
    /// There was no file.
    case first
    /// The file was broken. It is kept under this name.
    case afterBrokenFile(keptAs: String)
  }

  /// Why changes are not in the file. They count all the same, until the app
  /// quits.
  public enum Trouble: Equatable, Sendable {
    case newerFile
    case cannotRead(String)
    case cannotSave(String)
  }

  public private(set) var settings: SettingsSection
  public private(set) var start = Start.usual
  public private(set) var trouble: Trouble?
  private let file: SettingsFile

  /// `defaults` count when there is a file that cannot be used. `first` makes
  /// the settings for the very first start, and is not called otherwise.
  public init(file: SettingsFile, defaults: SettingsSection, first: () -> SettingsSection) {
    self.file = file
    settings = defaults
    switch file.read() {
    case .settings(let settings):
      self.settings = settings
    case .nothing:
      start = .first
      settings = first()
      save()
    case .broken:
      do {
        start = .afterBrokenFile(keptAs: try file.keepAside())
        save()
      } catch {
        trouble = .cannotRead(error.message)
      }
    case .newer:
      trouble = .newerFile
    case .outOfReach(let reason):
      trouble = .cannotRead(reason)
    }
  }

  /// The new settings count from now on, whether they can be saved or not.
  public mutating func change(to settings: SettingsSection) {
    guard settings != self.settings else { return }
    self.settings = settings
    if mayReplaceFile { save() }
  }

  /// What the user can do about the trouble: a file that this app cannot use
  /// gets a dated name, and a new one takes its place.
  public mutating func saveAnyway() {
    do {
      if !mayReplaceFile { _ = try file.keepAside() }
      trouble = nil
      save()
    } catch {
      trouble = .cannotRead(error.message)
    }
  }

  /// The settings are those of the user, and not the defaults because the file
  /// could not be used.
  public var knowsTheUser: Bool {
    if case .afterBrokenFile = start { return false }
    return mayReplaceFile
  }

  private var mayReplaceFile: Bool {
    switch trouble {
    case nil, .cannotSave: true
    case .newerFile, .cannotRead: false
    }
  }

  private mutating func save() {
    do {
      try file.replace(with: settings)
      trouble = nil
    } catch {
      trouble = .cannotSave(error.message)
    }
  }
}
