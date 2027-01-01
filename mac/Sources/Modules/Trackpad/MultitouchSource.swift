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

  private var open: (framework: MultitouchFramework, started: [MTDevice])?

  private let findFramework: () -> MultitouchFramework?

  public convenience init() { self.init { .ofThisMac() } }

  init(findFramework: @escaping () -> MultitouchFramework?) {
    self.findFramework = findFramework
  }

  public func start(_ report: @escaping @Sendable (RawTouch) -> Void) throws(ModuleProblem) {
    guard let framework = findFramework() else {
      throw ModuleProblem("This macOS does not let the app read touches")
    }
    let list = framework.listDevices()
    let trackpads = list?.takeUnretainedValue() ?? ([] as CFArray)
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
    open = (framework, started)
    if started.isEmpty {
      stop()
      list?.release()
      throw ModuleProblem("No trackpad found")
    }
  }

  /// The list of the devices is never released, nor is it in 4.5.3. macOS may
  /// still be delivering a touch, and does not say when it is done. That keeps
  /// a few hundred bytes each time the trackpads are opened.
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
