import Foundation
import Host
import Synchronization

/// The trackpads of this Mac, through a framework of macOS that Apple does not
/// document. It is looked up while the app runs: if a later macOS changes it,
/// the module says so and the app goes on.
public final class MultitouchSource: TouchSource {
  /// The framework calls a plain C function, which cannot know its source.
  private static let receiver = Mutex<Receiver?>(nil)

  /// Keep the struct around the function. A mutex wraps a bare function once
  /// more at each access, until freeing it all overflows the stack.
  private struct Receiver: Sendable {
    let report: @Sendable (RawTouch) -> Void
  }

  private var open: (framework: MultitouchFramework, trackpads: CFArray, started: [MTDevice])?

  public init() {}

  public func start(_ report: @escaping @Sendable (RawTouch) -> Void) throws(ModuleProblem) {
    guard let framework = MultitouchFramework() else {
      throw ModuleProblem("This macOS does not let the app read touches")
    }
    let trackpads = framework.listDevices()
    Self.receiver.withLock { $0 = Receiver(report: report) }
    var started: [MTDevice] = []
    for index in 0..<CFArrayGetCount(trackpads) {
      guard let device = CFArrayGetValueAtIndex(trackpads, index) else { continue }
      let trackpad = MTDevice(mutating: device)
      framework.register(trackpad, contactsReported)
      if framework.start(trackpad, 0) == 0 {
        started.append(trackpad)
      } else {
        framework.unregister(trackpad, contactsReported)
      }
    }
    open = (framework, trackpads, started)
    if started.isEmpty {
      stop()
      throw ModuleProblem("No trackpad found")
    }
  }

  public func stop() {
    guard let open else { return }
    for trackpad in open.started {
      open.framework.unregister(trackpad, contactsReported)
      open.framework.stop(trackpad)
    }
    Self.receiver.withLock { $0 = nil }
    self.open = nil
  }

  fileprivate static func pass(_ touch: RawTouch) {
    let receiver = receiver.withLock { $0 }
    receiver?.report(touch)
  }
}

private let contactsReported: ContactCallback = { device, contacts, count, seconds, _ in
  let id = UInt64(UInt(bitPattern: device))
  MultitouchSource.pass(
    RawTouch(device: id, contacts: contacts, count: count, seconds: seconds))
}

private typealias MTDevice = UnsafeMutableRawPointer
/// The device, its contact records, how many, the time in seconds, and the
/// number of the report.
private typealias ContactCallback =
  @convention(c) (
    UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32
  ) -> Void

/// The functions of the framework that this app uses.
private struct MultitouchFramework {
  let createList: @convention(c) () -> Unmanaged<CFArray>?
  let register: @convention(c) (MTDevice, ContactCallback) -> Void
  let unregister: @convention(c) (MTDevice, ContactCallback) -> Void
  let start: @convention(c) (MTDevice, Int32) -> Int32
  let stop: @convention(c) (MTDevice) -> Void

  /// Nil if the framework or one of the functions is not there.
  init?() {
    let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
    guard let library = dlopen(path, RTLD_LAZY),
      let createList = dlsym(library, "MTDeviceCreateList"),
      let register = dlsym(library, "MTRegisterContactFrameCallback"),
      let unregister = dlsym(library, "MTUnregisterContactFrameCallback"),
      let start = dlsym(library, "MTDeviceStart"),
      let stop = dlsym(library, "MTDeviceStop")
    else { return nil }
    self.createList = unsafeBitCast(createList, to: (@convention(c) () -> Unmanaged<CFArray>?).self)
    self.register = unsafeBitCast(
      register, to: (@convention(c) (MTDevice, ContactCallback) -> Void).self)
    self.unregister = unsafeBitCast(
      unregister, to: (@convention(c) (MTDevice, ContactCallback) -> Void).self)
    self.start = unsafeBitCast(start, to: (@convention(c) (MTDevice, Int32) -> Int32).self)
    self.stop = unsafeBitCast(stop, to: (@convention(c) (MTDevice) -> Void).self)
  }

  func listDevices() -> CFArray {
    createList()?.takeRetainedValue() ?? ([] as CFArray)
  }
}
