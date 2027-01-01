import Foundation
import IOKit

typealias MTDevice = UnsafeMutableRawPointer
/// The device, its contact records, how many, the time in seconds, and the
/// number of the report.
typealias ContactCallback =
  @convention(c) (
    UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32
  ) -> Void

/// The functions of the framework that this app uses.
struct MultitouchFramework {
  let createList: @convention(c) () -> Unmanaged<CFArray>?
  let register: @convention(c) (MTDevice, ContactCallback) -> Void
  let unregister: @convention(c) (MTDevice, ContactCallback) -> Void
  let start: @convention(c) (MTDevice, Int32) -> Int32
  let stop: @convention(c) (MTDevice) -> Void
  /// Stays the same until the trackpad goes. When it comes back, it has another.
  /// The address of a device does not do: it is another one in each list. Zero if
  /// there is no telling, which gestures can do without.
  let identity: (MTDevice) -> UInt64
}

extension MultitouchFramework {
  /// Nil if the framework or one of the functions is not there.
  static func ofThisMac() -> Self? {
    let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let library = dlopen(path, RTLD_LAZY),
      let createList = dlsym(library, "MTDeviceCreateList"),
      let register = dlsym(library, "MTRegisterContactFrameCallback"),
      let unregister = dlsym(library, "MTUnregisterContactFrameCallback"),
      let start = dlsym(library, "MTDeviceStart"),
      let stop = dlsym(library, "MTDeviceStop")
    else { return nil }
    let service = dlsym(library, "MTDeviceGetService").map {
      unsafeBitCast($0, to: (@convention(c) (MTDevice) -> io_service_t).self)
    }
    return Self(
      createList: unsafeBitCast(createList, to: (@convention(c) () -> Unmanaged<CFArray>?).self),
      register: unsafeBitCast(
        register, to: (@convention(c) (MTDevice, ContactCallback) -> Void).self),
      unregister: unsafeBitCast(
        unregister, to: (@convention(c) (MTDevice, ContactCallback) -> Void).self),
      start: unsafeBitCast(start, to: (@convention(c) (MTDevice, Int32) -> Int32).self),
      stop: unsafeBitCast(stop, to: (@convention(c) (MTDevice) -> Void).self),
      identity: { device in
        var id: UInt64 = 0
        // The service belongs to the device, so it is not released here.
        if let service { IORegistryEntryGetRegistryEntryID(service(device), &id) }
        return id
      })
  }

  /// The devices live as long as the list. Whoever starts one of them has to
  /// keep it for good: see `MultitouchSource.stop`.
  func listDevices() -> Unmanaged<CFArray>? { createList() }
}
