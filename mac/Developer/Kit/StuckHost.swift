import Actions
import CoreGraphics
import Foundation
import Host

/// A module that blocks the queue of the Host while it starts. It stands for
/// any fault that makes the Host hang.
public final class StuckModule: Module {
  public let id = "stuck"
  public let title = "Stuck"
  private let ms: Double
  private let begins: @Sendable () -> Void

  public init(forMs ms: Double, begins: @escaping @Sendable () -> Void = {}) {
    self.ms = ms
    self.begins = begins
  }

  public func start(sending _: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem) {
    begins()
    Thread.sleep(forTimeInterval: ms / 1000)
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
  public var frontAppSinceMs: Double { 0 }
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
