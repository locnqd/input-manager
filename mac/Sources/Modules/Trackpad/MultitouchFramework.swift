import Foundation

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
    return Self(
      createList: unsafeBitCast(createList, to: (@convention(c) () -> Unmanaged<CFArray>?).self),
      register: unsafeBitCast(
        register, to: (@convention(c) (MTDevice, ContactCallback) -> Void).self),
      unregister: unsafeBitCast(
        unregister, to: (@convention(c) (MTDevice, ContactCallback) -> Void).self),
      start: unsafeBitCast(start, to: (@convention(c) (MTDevice, Int32) -> Int32).self),
      stop: unsafeBitCast(stop, to: (@convention(c) (MTDevice) -> Void).self))
  }

  /// The devices live as long as the list. Whoever starts one of them has to
  /// keep it for good: see `MultitouchSource.stop`.
  func listDevices() -> Unmanaged<CFArray>? { createList() }
}
