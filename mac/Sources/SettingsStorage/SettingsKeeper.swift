import Foundation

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
    /// Somebody damaged it while the app was running. It may be half edited.
    case brokenFile
    case cannotRead(String)
    case cannotSave(String)
  }

  public private(set) var settings: SettingsSection
  public private(set) var start = Start.usual
  public private(set) var trouble: Trouble?
  public let file: SettingsFile
  /// What the file held when it was last read or written. Nil if it held
  /// nothing that the app could use, unless `trouble` says why already.
  private var known: Data?
  /// The next save writes over something that the app could not use.
  private var owesCopy = false

  /// `defaults` count when there is a file that cannot be used. `first` makes
  /// the settings for the very first start, and is not called otherwise.
  public init(file: SettingsFile, defaults: SettingsSection, first: () -> SettingsSection) {
    self.file = file
    settings = defaults
    let (contents, data) = file.look()
    switch contents {
    case .settings(let settings):
      self.settings = settings
      known = data
    case .nothing:
      start = .first
      settings = first()
      save()
    case .broken:
      do {
        try file.askWhetherReadOnly()
        start = .afterBrokenFile(keptAs: try file.keepAside())
        save()
      } catch {
        known = data
        trouble = .cannotRead("It is damaged and cannot be put aside: \(error.message)")
      }
    case .newer:
      trouble = .newerFile
    case .outOfReach(let reason):
      trouble = .cannotRead(reason)
    }
  }

  /// The new settings count from now on, whether they can be saved or not.
  /// `unusable` names the entries that the app cannot use as they are. Before
  /// one of them is written over, a copy of the file gets a dated name.
  public mutating func change(
    unusable: (SettingsSection) -> [String] = { _ in [] },
    _ edit: (inout SettingsSection) -> Void
  ) {
    look()
    let before = settings
    edit(&settings)
    if unusable(before).contains(where: { before.value(at: $0) != settings.value(at: $0) }) {
      owesCopy = true
    }
    if settings != before, mayReplaceFile { save() }
  }

  /// Takes over what somebody else wrote into the file. What the app cannot use
  /// it leaves alone, and the settings in use go on: those from before, or the
  /// defaults if there never was a usable file. If the file is gone, the next
  /// change writes it again.
  public mutating func look() {
    let (contents, data) = file.look()
    if contents != .nothing, data != nil, data == known { return }
    known = nil
    owesCopy = false
    switch contents {
    case .nothing:
      if !mayReplaceFile { trouble = nil }
    case .settings(let settings):
      self.settings = settings
      known = data
      trouble = nil
    case .broken: trouble = .brokenFile
    case .newer: trouble = .newerFile
    case .outOfReach(let reason): trouble = .cannotRead(reason)
    }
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
    case .newerFile, .brokenFile, .cannotRead: false
    }
  }

  private mutating func save() {
    do {
      // Without `known` there is no such file any more.
      known = try file.replace(with: settings, keepsCopy: owesCopy && known != nil)
      owesCopy = false
      trouble = nil
    } catch {
      trouble = .cannotSave(error.message)
    }
  }
}
