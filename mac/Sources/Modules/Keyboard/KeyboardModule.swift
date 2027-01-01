import Host
import SettingsStorage

/// Changes what keys do, for each keyboard by itself. It never hears a key: it
/// tells macOS once what should become what, and macOS does the rest.
public final class KeyboardModule: Module {
  public let id = "keyboard"
  public let title = "Changed keys"

  private let tables: KeyTables

  public init(tables: KeyTables) { self.tables = tables }

  public func take(_ settings: SettingsSection) {
    tables.wish(KeyboardSettings(settings).changes)
  }

  public func start(
    sending send: @escaping @Sendable (ModuleEvent) -> Void
  ) throws(ModuleProblem) {
    tables.system.watch { send(.devicesChanged) }
    tables.start { send(.trouble($0)) }
  }

  public func stop() {
    tables.system.stopWatching()
    tables.stop()
  }

  /// A keyboard that comes gets its table here. Starting anew would give back the
  /// keys of all others for a moment.
  public func hasOtherDevices() -> Bool {
    tables.look()
    return false
  }
}
