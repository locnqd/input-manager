import Actions
import CoreGraphics
import Foundation
import Host
import Synchronization

import class Host.Host  // Foundation has a Host too.

/// A module that blocks the queue of the Host while it starts. It stands for
/// any fault that makes the Host hang.
public final class StuckModule: Module, Sendable {
  public let id = "stuck"
  public let title = "Stuck"
  private let mostMs: Double
  private let hangs = Atomic<Bool>(false)
  private let isLetGo = DispatchSemaphore(value: 0)

  /// The Host hangs until `letGo`, or for this long.
  public init(mostMs: Double) { self.mostMs = mostMs }

  public var isHanging: Bool { hangs.load(ordering: .sequentiallyConsistent) }

  /// Returns when the Host hangs.
  public func hang(_ host: Host) async {
    Task { await host.register(self) }
    while !isHanging { try? await Task.sleep(for: .milliseconds(1)) }
  }

  /// False if the Host did not hang until now.
  public func letGo() -> Bool {
    defer { isLetGo.signal() }
    return isHanging
  }

  public func start(sending _: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem) {
    hangs.store(true, ordering: .sequentiallyConsistent)
    _ = isLetGo.wait(timeout: .now() + mostMs / 1000)
    hangs.store(false, ordering: .sequentiallyConsistent)
  }
  public func stop() {}
}

/// A desktop where nothing is selected and nothing can be pressed. So a search
/// waits as long as it ever does, for a copy that never comes.
public struct IdleDesktop: Desktop {
  public init() {}

  public var clipboard: any Clipboard { SilentClipboard() }
  public var pointer: CGPoint { .zero }
  public var nowMs: Double { SystemClock().nowMs }
  public func isSameAppInFront(asAtMs ms: Double) -> Bool { true }
  public func sleep(ms: Double) { Thread.sleep(forTimeInterval: ms / 1000) }
  public func post(_ input: Input) {}
  public func notifyDock(_ message: DockMessage) {}
  public func openInDefaultBrowser(_ url: URL, inBackground: Bool) {}
  public func open(_ url: URL, in app: FrontApp, failed: @escaping @Sendable () -> Void) {}
  public func frontApp(at point: CGPoint) -> FrontApp? { nil }
  public func link(at point: CGPoint, in app: FrontApp, while isWanted: () -> Bool) -> Link? {
    nil
  }

  private struct SilentClipboard: Clipboard {
    var isReadable: Bool { true }
    var changeCount: Int { 0 }
    var text: String? { nil }
    var isEmpty: Bool { true }
    func contents() -> ClipboardContents? { ClipboardContents() }
    func replace(with contents: ClipboardContents) {}
  }
}
