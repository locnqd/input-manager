import Actions
import CoreGraphics
import Foundation
import Synchronization

/// Lets keys through only while `obstacle` finds nothing wrong, and looks right
/// before each one. At the first obstacle the run is over: nothing is pressed
/// any more. Clicks, links and the Dock are never let through.
final class GuardedDesktop: Desktop {
  struct Pressed: Equatable {
    var atMs: Double
    var input: Input
  }

  private struct State {
    var pressed: [Pressed] = []
    var held: [Shortcut] = []
    var stoppedBecause: String?
  }

  private let real: any Desktop
  private let obstacle: @Sendable () -> String?
  private let state = Mutex(State())

  init(_ real: any Desktop, obstacle: @escaping @Sendable () -> String?) {
    self.real = real
    self.obstacle = obstacle
  }

  /// Everything that really went out.
  var pressed: [Pressed] { state.withLock { $0.pressed } }
  var stoppedBecause: String? { state.withLock { $0.stoppedBecause } }

  func post(_ input: Input) {
    state.withLock { state in
      guard case .key(let shortcut, let isDown) = input else {
        return Self.stop(&state, because: "a click was asked for")
      }
      if isDown {
        guard state.stoppedBecause == nil else { return }
        if let obstacle = obstacle() { return Self.stop(&state, because: obstacle) }
        state.held.append(shortcut)
      } else {
        // A key that is down is always released, or it would stay down.
        guard let index = state.held.firstIndex(of: shortcut) else { return }
        state.held.remove(at: index)
      }
      real.post(input)
      state.pressed.append(Pressed(atMs: real.nowMs, input: input))
    }
  }

  func notifyDock(_ message: DockMessage) { stop(because: "the Dock was asked for") }
  func openInDefaultBrowser(_ url: URL, inBackground: Bool) { stop(because: "a link was opened") }
  func open(_ url: URL, in app: FrontApp, failed: @escaping @Sendable () -> Void) {
    stop(because: "a link was opened")
  }

  var clipboard: any Clipboard { real.clipboard }
  var pointer: CGPoint { real.pointer }
  var nowMs: Double { real.nowMs }
  func isSameAppInFront(asAtMs ms: Double) -> Bool { real.isSameAppInFront(asAtMs: ms) }
  func sleep(ms: Double) { real.sleep(ms: ms) }
  func frontApp(at point: CGPoint) -> FrontApp? { nil }
  func link(at point: CGPoint, in app: FrontApp, while isWanted: () -> Bool) -> Link? { nil }

  private func stop(because reason: String) {
    state.withLock { Self.stop(&$0, because: reason) }
  }

  private static func stop(_ state: inout State, because reason: String) {
    state.stoppedBecause = state.stoppedBecause ?? reason
  }
}
