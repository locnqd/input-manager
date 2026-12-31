import AppKit
import Synchronization

/// Knows which app was in front at which time. macOS only tells which one it is
/// now.
final class FrontAppWatch: Sendable {
  private struct Stay {
    var app: pid_t?
    var sinceMs = -Double.infinity
  }

  /// Far more than anybody can change apps while an action waits.
  private static let mostStays = 50

  private let look: @Sendable () -> pid_t?
  private let nowMs: @Sendable () -> Double
  /// The newest last. Never empty.
  private let stays: Mutex<[Stay]>

  init(look: @escaping @Sendable () -> pid_t?, nowMs: @escaping @Sendable () -> Double) {
    self.look = look
    self.nowMs = nowMs
    stays = Mutex([Stay(app: look())])
  }

  /// Whether the app in front now was there at that time too. Other apps may
  /// have been there in between.
  func isSameApp(asAtMs ms: Double) -> Bool {
    let app = lookAgain()
    return stays.withLock { stays in
      guard let then = stays.last(where: { $0.sinceMs <= ms }) else { return false }
      return then.app == app
    }
  }

  /// Also called by hand, in case macOS has not told yet.
  @discardableResult
  func lookAgain() -> pid_t? {
    stays.withLock { stays in
      let app = look()
      if app != stays.last?.app {
        stays.append(Stay(app: app, sinceMs: nowMs()))
        stays = stays.suffix(Self.mostStays)
      }
      return app
    }
  }

  /// For the whole life of the app: it holds one observer of macOS, which costs
  /// nothing while no other app comes to the front.
  static let shared: FrontAppWatch = {
    let watch = FrontAppWatch(
      look: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
      nowMs: { MacDesktop.uptimeMs })
    let observer = NSWorkspace.shared.observe(\.frontmostApplication) { _, _ in watch.lookAgain() }
    // Without an owner it would stop at once.
    _ = Unmanaged.passRetained(observer)
    return watch
  }()
}
