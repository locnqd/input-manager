import ModuleKit
import MouseModule
import TrackpadModule

/// Every module of the app, in the order of the window. A new one needs its
/// folder and a line here.
@MainActor let allModules: [any ModuleEntry] = [
  TrackpadEntry(),
  MouseEntry(),
]
