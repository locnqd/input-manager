import Foundation
import IOKit

/// Tells when a trackpad comes or goes. The framework that reports the touches
/// does not. One trackpad can lead to several notices.
public protocol DeviceWatching: AnyObject {
  /// `changed` may be called from any thread.
  func start(_ changed: @escaping @Sendable () -> Void)
  func stop()
}

/// Asks macOS. Nothing is opened for that.
public final class DeviceWatch: DeviceWatching {
  private final class Listener: Sendable {
    let changed: @Sendable () -> Void
    let queue = DispatchQueue(label: "Trackpads")

    init(changed: @escaping @Sendable () -> Void) { self.changed = changed }
  }

  private let name: String
  private var open: (port: IONotificationPortRef, iterators: [io_iterator_t], listener: Listener)?

  public convenience init() { self.init(devicesNamed: "AppleMultitouchDevice") }
  init(devicesNamed name: String) { self.name = name }

  public func start(_ changed: @escaping @Sendable () -> Void) {
    stop()
    guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
    let listener = Listener(changed: changed)
    IONotificationPortSetDispatchQueue(port, listener.queue)
    var iterators: [io_iterator_t] = []
    for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
      var iterator: io_iterator_t = 0
      let result = IOServiceAddMatchingNotification(
        port, kind, IOServiceMatching(name),
        { info, iterator in
          DeviceWatch.empty(iterator)
          Unmanaged<Listener>.fromOpaque(info!).takeUnretainedValue().changed()
        }, Unmanaged.passUnretained(listener).toOpaque(), &iterator)
      guard result == KERN_SUCCESS else { continue }
      // macOS tells of the next one only when all known ones are taken out.
      listener.queue.sync { Self.empty(iterator) }
      iterators.append(iterator)
    }
    open = (port, iterators, listener)
  }

  public func stop() {
    guard let open else { return }
    // On its queue, so that no news is under way.
    open.listener.queue.sync {
      for iterator in open.iterators { IOObjectRelease(iterator) }
      IONotificationPortDestroy(open.port)
    }
    self.open = nil
  }

  deinit { stop() }

  private static func empty(_ iterator: io_iterator_t) {
    while case let device = IOIteratorNext(iterator), device != 0 { IOObjectRelease(device) }
  }
}
