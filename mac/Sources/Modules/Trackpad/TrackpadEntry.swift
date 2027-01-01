import Host
import ModuleKit
import SettingsStorage
import SwiftUI

public struct TrackpadEntry: ModuleEntry {
  public let id = "trackpad"
  public let pageTitle = "Trackpad"
  public let title = "Trackpad gestures"
  public let symbol = "rectangle.and.hand.point.up.left"
  public let isOnAtFirst = true

  public init() {}

  public var defaults: SettingsSection {
    var section = SettingsSection()
    TrackpadSettings().write(to: &section)
    return section
  }

  public func makeModule() -> sending any Module { TrackpadModule() }

  public func add(_ section: SettingsSection, to choices: inout GestureChoices) {
    let settings = TrackpadSettings(section)
    choices.core = settings.core
    choices.shortcuts = settings.shortcuts
  }

  public func unusable(in section: SettingsSection) -> [String] {
    TrackpadSettings.unusable(in: section)
  }

  public func page(_ section: Binding<SettingsSection>) -> AnyView {
    AnyView(TrackpadPage(section: section))
  }
}
