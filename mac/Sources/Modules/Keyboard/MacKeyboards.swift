import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem
import InputCore
import Synchronization

/// The keyboards of this Mac. It opens no device and hears no key: it lists the
/// keyboards, and reads and writes their tables.
public final class MacKeyboards: KeyboardSystem {
  private let watch = Mutex<DeviceNotices?>(nil)

  public init() {}

  public func services() -> [any KeyboardService]? {
    // A new client each time, as an old one does not learn of new keyboards
    // without a loop that waits for them.
    let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    guard let list = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else {
      return nil
    }
    return list.compactMap { MacKeyboardService($0, of: client) }
  }

  public var inputMonitoring: InputMonitoring {
    switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
    case kIOHIDAccessTypeGranted: .allowed
    case kIOHIDAccessTypeDenied: .refused
    default: .notDecided
    }
  }

  public func askForInputMonitoring() { _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) }

  public func watch(_ changed: @escaping @Sendable () -> Void) {
    watch.withLock { $0 = DeviceNotices(changed) }
  }

  public func stopWatching() { watch.withLock { $0 = nil } }

  public var startOfTheMac: String {
    var size = 0
    let name = "kern.bootsessionuuid"
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
    var text = [UInt8](repeating: 0, count: size)
    guard sysctlbyname(name, &text, &size, nil, 0) == 0 else { return "" }
    return String(decoding: text.prefix { $0 != 0 }, as: UTF8.self)
  }
}

private struct MacKeyboardService: KeyboardService {
  private static let from = "HIDKeyboardModifierMappingSrc"
  private static let to = "HIDKeyboardModifierMappingDst"

  let number: UInt64
  private let service: IOHIDServiceClient
  /// The service is only good as long as its client.
  private let client: IOHIDEventSystemClient

  init?(_ service: IOHIDServiceClient, of client: IOHIDEventSystemClient) {
    let isKeyboard = IOHIDServiceClientConformsTo(
      service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard))
    guard isKeyboard != 0,
      let number = IOHIDServiceClientGetRegistryID(service) as? NSNumber
    else { return nil }
    self.number = number.uint64Value
    self.service = service
    self.client = client
  }

  private func property(_ name: String) -> CFTypeRef? {
    IOHIDServiceClientCopyProperty(service, name as CFString)
  }

  var vendor: Int? { property(kIOHIDVendorIDKey) as? Int }
  var product: Int? { property(kIOHIDProductIDKey) as? Int }
  var isBuiltIn: Bool { property(kIOHIDBuiltInKey) as? Bool ?? false }
  var name: String? { property(kIOHIDProductKey) as? String }

  func table() -> [KeyLine]? {
    guard let table = property(kIOHIDUserKeyUsageMapKey) else { return [] }
    guard let lines = table as? [[String: NSNumber]] else { return nil }
    let known = lines.compactMap { line -> KeyLine? in
      guard line.count == 2, let from = line[Self.from], let to = line[Self.to] else { return nil }
      return KeyLine(from: from.uint64Value, to: to.uint64Value)
    }
    return known.count == lines.count ? known : nil
  }

  func set(_ table: [KeyLine]) -> Bool {
    let lines = table.map {
      [Self.from: NSNumber(value: $0.from), Self.to: NSNumber(value: $0.to)]
    }
    return IOHIDServiceClientSetProperty(
      service, kIOHIDUserKeyUsageMapKey as CFString, lines as CFArray)
  }

  func switchCapsLockOff() {
    _ = IOHIDServiceClientSetProperty(
      service, kIOHIDServiceCapsLockStateKey as CFString, kCFBooleanFalse)
  }
}

/// Tells when an input device comes or goes. Nothing is opened for that.
private final class DeviceNotices: @unchecked Sendable {
  private final class Listener: Sendable {
    let changed: @Sendable () -> Void
    init(_ changed: @escaping @Sendable () -> Void) { self.changed = changed }
  }

  private let port: IONotificationPortRef
  private let listener: Listener
  private let queue = DispatchQueue(label: "Keyboards come and go")
  // Only used while it is made and when it goes.
  private var iterators: [io_iterator_t] = []

  init?(_ changed: @escaping @Sendable () -> Void) {
    guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
    self.port = port
    listener = Listener(changed)
    IONotificationPortSetDispatchQueue(port, queue)
    for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
      var iterator: io_iterator_t = 0
      let result = IOServiceAddMatchingNotification(
        port, kind, IOServiceMatching(kIOHIDDeviceKey),
        { info, iterator in
          DeviceNotices.empty(iterator)
          Unmanaged<Listener>.fromOpaque(info!).takeUnretainedValue().changed()
        }, Unmanaged.passUnretained(listener).toOpaque(), &iterator)
      guard result == KERN_SUCCESS else { continue }
      // macOS tells of the next one only when all known ones are taken out.
      queue.sync { Self.empty(iterator) }
      iterators.append(iterator)
    }
  }

  deinit {
    // On its queue, so that no news is under way.
    queue.sync {
      for iterator in iterators { IOObjectRelease(iterator) }
      IONotificationPortDestroy(port)
    }
  }

  private static func empty(_ iterator: io_iterator_t) {
    while case let device = IOIteratorNext(iterator), device != 0 { IOObjectRelease(device) }
  }
}
