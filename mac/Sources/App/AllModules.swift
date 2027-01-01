import Foundation
import KeyboardModule
import ModuleKit
import MouseModule
import TrackpadModule

/// Every module of the app, in the order of the window. A new one needs its
/// folder and a line here.
@MainActor func allModules(
  settingsFolder: URL, log: @escaping @Sendable (String) -> Void = writeToLog
) -> [any ModuleEntry] {
  [
    TrackpadEntry(),
    MouseEntry(),
    KeyboardEntry(folder: settingsFolder, log: log),
  ]
}
