import Host
import ModuleKit
import SettingsStorage
import SwiftUI

public struct MouseEntry: ModuleEntry {
  public let id = "mouse"
  public let pageTitle = "Mouse"
  public let title = "Reverse the mouse wheel"
  public let symbol = "computermouse"
  public let isOnAtFirst = false

  public init() {}

  public func makeModule() -> sending any Module { MouseModule() }

  public func page(_: Binding<SettingsSection>) -> AnyView {
    AnyView(
      Section {
        Text(
          """
          When this is on, the wheel scrolls the classic way: down moves you down the page. The \
          trackpad keeps its natural direction.
          """)
        Text(
          """
          It changes nothing while “Natural scrolling” is off in System Settings, because the \
          wheel scrolls the classic way then anyway.
          """)
      }
      .foregroundStyle(.secondary))
  }
}
