import CoreGraphics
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

  public init() {}

  public func open(for watcher: ScrollWatcher) -> Bool {
    // The first place of all, so that no app sees what is held back.
    let port = CGEvent.tapCreate(
      tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
      eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,
      callback: ScrollWatcher.callback,
      userInfo: Unmanaged.passUnretained(watcher).toOpaque())
    guard let port else { return false }
    // Off until its thread listens, or else scrolling would wait for that.
    CGEvent.tapEnable(tap: port, enable: false)

    let ready = DispatchSemaphore(value: 0)
    nonisolated(unsafe) let sharedPort = port
    let thread = Thread { [self] in
      let runLoop = CFRunLoopGetCurrent()!
      CFRunLoopAddSource(
        runLoop, CFMachPortCreateRunLoopSource(nil, sharedPort, 0), .commonModes)
      current.withLock { $0 = Open(port: sharedPort, runLoop: runLoop) }
      CGEvent.tapEnable(tap: sharedPort, enable: true)
      ready.signal()
      CFRunLoopRun()
      // Until here the callback may still ask for it.
      withExtendedLifetime(watcher) {}
    }
    thread.name = "Scrolling"
    thread.qualityOfService = .userInteractive
    thread.start()
    ready.wait()
    return true
  }

  public func switchOn() -> Bool {
    guard let open = current.withLock({ $0 }) else { return false }
    CGEvent.tapEnable(tap: open.port, enable: true)
    return CGEvent.tapIsEnabled(tap: open.port)
  }

  public func close() {
    let open = current.withLock { current in
      defer { current = nil }
      return current
    }
    guard let open else { return }
    CGEvent.tapEnable(tap: open.port, enable: false)
    // On its own thread, so that no event is in the callback meanwhile. The
    // block waits there even if the loop has not begun yet.
    CFRunLoopPerformBlock(open.runLoop, CFRunLoopMode.commonModes.rawValue) {
      CFMachPortInvalidate(open.port)
      CFRunLoopStop(open.runLoop)
    }
    CFRunLoopWakeUp(open.runLoop)
  }
}
