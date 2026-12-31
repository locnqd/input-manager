import AppKit
import Synchronization

/// Knows since when the app in front is there. macOS only tells which one it is
/// now.
final class FrontAppWatch: Sendable {
  private struct State {
    var app: pid_t?
    var sinceMs = -Double.infinity
  }

  private let look: @Sendable () -> pid_t?
  private let nowMs: @Sendable () -> Double
  private let state: Mutex<State>

  init(look: @escaping @Sendable () -> pid_t?, nowMs: @escaping @Sendable () -> Double) {
    self.look = look
    self.nowMs = nowMs
    state = Mutex(State(app: look()))
  }

  /// Looks again as well, in case macOS has not told yet.
  var sinceMs: Double {
    let app = look()
    return state.withLock { state in
      if app != state.app { state = State(app: app, sinceMs: nowMs()) }
      return state.sinceMs
    }
  }

  /// For the whole life of the app: it holds one observer of macOS, which costs
  /// nothing while no other app comes to the front.
  static let shared: FrontAppWatch = {
    let watch = FrontAppWatch(
      look: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
      nowMs: { MacDesktop.uptimeMs })
    let observer = NSWorkspace.shared.observe(\.frontmostApplication) { _, _ in _ = watch.sinceMs }
    // Without an owner it would stop at once.
    _ = Unmanaged.passRetained(observer)
    return watch
  }()
}
