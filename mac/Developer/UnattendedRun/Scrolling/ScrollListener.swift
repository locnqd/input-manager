import CoreGraphics
import Foundation

/// Hears the scroll events that are on their way to the apps, after every other
/// tap. It cannot change or stop one.
///
/// The port may be used from any thread, which Swift cannot know.
final class ScrollListener: @unchecked Sendable {
  private let port: CFMachPort

  /// Nil if macOS does not allow it.
  init?(telling stream: ScrollStream) {
    let callback: CGEventTapCallBack = { _, type, event, info in
      if type == .scrollWheel, let info {
        Unmanaged<ScrollStream>.fromOpaque(info).takeUnretainedValue().arrived(event)
      }
      return Unmanaged.passUnretained(event)
    }
    // The stream is never freed: an event may still be on its way at the end.
    let port = CGEvent.tapCreate(
      tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
      eventsOfInterest: CGEventMask(1) << CGEventType.scrollWheel.rawValue,
      callback: callback, userInfo: Unmanaged.passRetained(stream).toOpaque())
    guard let port else { return nil }
    self.port = port

    nonisolated(unsafe) let source = CFMachPortCreateRunLoopSource(nil, port, 0)
    let thread = Thread {
      CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
      CFRunLoopRun()
    }
    thread.qualityOfService = .userInteractive
    thread.start()
  }

  func stop() { CFMachPortInvalidate(port) }
}
