import ApplicationServices
import Foundation
import Synchronization

/// The event tap of macOS, with a thread of its own that does nothing else.
/// Closed, there is neither tap nor thread.
public final class SystemTap: ScrollTap {
  /// These two may be used from any thread, which Swift cannot know.
  private struct Open: @unchecked Sendable {
    let port: CFMachPort
    let runLoop: CFRunLoop
  }
  private let current = Mutex<Open?>(nil)
  private let calls: SystemTapCalls
  /// How often the thread makes sure that the port is alive.
  private let looksEveryS: Double

  public convenience init() { self.init(calls: .real) }

  init(calls: SystemTapCalls, looksEveryS: Double = 5) {
    self.calls = calls
    self.looksEveryS = looksEveryS
  }

  public var isAllowed: Bool { calls.isAllowed() }

  public func open(for watcher: ScrollWatcher) -> Bool {
    let answered = DispatchSemaphore(value: 0)
    let thread = Thread { [self] in
      // The thread makes the tap itself and listens at once. So no scrolling
      // waits for the thread, and the tap never has to be off meanwhile, which
      // macOS might report like a fault.
      let port = calls.make(watcher)
      if let port { listen(to: port) }
      answered.signal()
      if let port { stay(with: port, for: watcher) }
    }
    thread.name = "Scrolling"
    thread.qualityOfService = .userInteractive
    thread.start()
    answered.wait()
    return current.withLock { $0 != nil }
  }

  private func listen(to port: CFMachPort) {
    let runLoop = CFRunLoopGetCurrent()!
    CFRunLoopAddSource(runLoop, CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
    let open = Open(port: port, runLoop: runLoop)
    current.withLock { $0 = open }
  }

  /// Returns when the tap was closed, or when its port died. macOS does not
  /// wake the thread for the latter, so it looks.
  private func stay(with port: CFMachPort, for watcher: ScrollWatcher) {
    while CFRunLoopRunInMode(.defaultMode, looksEveryS, false) != .stopped {
      if !CFMachPortIsValid(port) { return watcher.tapDied() }
    }
  }

  public func switchOn() -> Bool {
    guard let open = current.withLock({ $0 }) else { return false }
    calls.enable(open.port, true)
    return calls.isEnabled(open.port)
  }

  public func close() {
    let open = current.withLock { current in
      defer { current = nil }
      return current
    }
    guard let open else { return }
    calls.enable(open.port, false)
    // On its own thread, so that no event is in the callback meanwhile. The
    // block waits there even if the loop has not begun yet.
    CFRunLoopPerformBlock(open.runLoop, CFRunLoopMode.commonModes.rawValue) {
      CFMachPortInvalidate(open.port)
      CFRunLoopStop(open.runLoop)
    }
    CFRunLoopWakeUp(open.runLoop)
  }
}

/// What the tap asks of macOS. A test puts its own answers here.
struct SystemTapCalls: Sendable {
  var isAllowed: @Sendable () -> Bool
  /// Nil if macOS does not allow it.
  var make: @Sendable (ScrollWatcher) -> CFMachPort?
  var enable: @Sendable (CFMachPort, Bool) -> Void
  var isEnabled: @Sendable (CFMachPort) -> Bool

  static let real = SystemTapCalls(
    isAllowed: { AXIsProcessTrusted() },
    make: { watcher in
      // The first place of all, so that no app sees what is held back.
      CGEvent.tapCreate(
        tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,
        callback: ScrollWatcher.callback,
        userInfo: Unmanaged.passUnretained(watcher).toOpaque())
    },
    enable: { CGEvent.tapEnable(tap: $0, enable: $1) },
    isEnabled: { CGEvent.tapIsEnabled(tap: $0) })
}
