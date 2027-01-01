import Foundation
import Host
import ModuleKit
import SettingsStorage
import SwiftUI

/// Changed keys are one part of this module, with a switch of its own. The module
/// runs while a part is on.
public struct KeyboardEntry: ModuleEntry {
  public let id = "keyboard"
  public let pageTitle = "Keyboard"
  public let title = "Changed keys"
  public let symbol = "keyboard"
  public let isOnAtFirst = false
  public var defaults: SettingsSection { KeyboardSettings.defaults }

  private let tables: KeyTables
  let state: KeyboardPageState

  /// `folder` is that of the settings. What the app puts into macOS is noted
  /// down there.
  public init(
    folder: URL, system: any KeyboardSystem = MacKeyboards(),
    log: @escaping @Sendable (String) -> Void
  ) {
    tables = KeyTables(folder: folder, system: system, log: log)
    state = KeyboardPageState(tables: tables)
  }

  public func isOn(in section: SettingsSection) -> Bool {
    KeyboardSettings.isOn(in: section) ?? isOnAtFirst
  }

  public func setOn(_ isOn: Bool, in section: inout SettingsSection) {
    KeyboardSettings.setOn(isOn, in: &section)
  }

  public func makeModule() -> sending any Module { KeyboardModule(tables: tables) }

  public func unusable(in section: SettingsSection) -> [String] {
    KeyboardSettings.unusable(in: section)
  }

  public func whilePageIsShown() async { await state.whilePageIsShown() }

  public func page(_ section: Binding<SettingsSection>) -> AnyView {
    AnyView(KeyboardPage(section: section, state: state))
  }
}
