import Host
import SettingsStorage
import SwiftUI

/// Everything that the app has to know about a module: how to make it, and
/// what to show for it. The app has one list of these.
@MainActor
public protocol ModuleEntry {
  /// The name used in settings and logs, such as "trackpad". It is also that of
  /// the section in the settings file.
  var id: String { get }
  /// The name of its page, such as "Trackpad".
  var pageTitle: String { get }
  /// What its switch turns on, such as "Trackpad gestures".
  var title: String { get }
  /// The name of an SF Symbol.
  var symbol: String { get }
  /// Whether it is on until the user decides.
  var isOnAtFirst: Bool { get }
  /// What stands in its section until the user changes it.
  var defaults: SettingsSection { get }

  /// What the section says about the switch. Usually that is its "on".
  func isOn(in section: SettingsSection) -> Bool
  func setOn(_ isOn: Bool, in section: inout SettingsSection)

  func makeModule() -> sending any Module

  /// Puts in what the module's section says about gestures, if anything.
  func add(_ section: SettingsSection, to choices: inout GestureChoices)

  /// The entries in its section, such as "taps.window_ms", that it cannot use as
  /// they are. Those of another kind than in `defaults` the app finds itself.
  func unusable(in section: SettingsSection) -> [String]

  /// What is on its page, below the switch.
  func page(_ section: Binding<SettingsSection>) -> AnyView
  /// Runs while its page is shown. It is cancelled when the user goes to another
  /// page or closes the window, so what the page began can end here. No view of
  /// the page has to be there for that.
  func whilePageIsShown() async
}

extension ModuleEntry {
  public var defaults: SettingsSection { SettingsSection() }
  public func isOn(in section: SettingsSection) -> Bool { section.flag("on") ?? isOnAtFirst }
  public func setOn(_ isOn: Bool, in section: inout SettingsSection) {
    section.set("on", to: isOn)
  }
  public func add(_: SettingsSection, to _: inout GestureChoices) {}
  public func unusable(in _: SettingsSection) -> [String] { [] }
  public func whilePageIsShown() async {}
}
