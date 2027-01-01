import Dispatch
import Foundation

/// Whether "Natural scrolling" is on: as the user set it, or made up.
public protocol ScrollDirection: AnyObject {
  /// Tells how it is now, and then each change. From any thread.
  func watch(_ tell: @escaping @Sendable (_ isNatural: Bool) -> Void)
  func stop()
}

/// The setting under Trackpad and Mouse in the System Settings.
public final class SystemScrollDirection: ScrollDirection {
  /// macOS does not say when it changes, so this looks again now and then.
  private static let looksEverySeconds = 5
  private static let key = "com.apple.swipescrolldirection"

  private var timer: (any DispatchSourceTimer)?

  public init() {}

  public func watch(_ tell: @escaping @Sendable (Bool) -> Void) {
    stop()
    let queue = DispatchQueue(label: "Scroll direction", qos: .utility)
    let timer = DispatchSource.makeTimerSource(queue: queue)
    nonisolated(unsafe) var told: Bool?  // only used on the queue
    timer.setEventHandler {
      let isNatural = Self.isNatural(UserDefaults.standard.object(forKey: Self.key))
      if isNatural != told { tell(isNatural) }
      told = isNatural
    }
    timer.schedule(
      deadline: .now(), repeating: .seconds(Self.looksEverySeconds), leeway: .seconds(1))
    timer.activate()
    self.timer = timer
  }

  public func stop() {
    timer?.cancel()
    timer = nil
  }

  /// macOS writes the setting down only once the user changed it. Until then
  /// natural scrolling is on.
  static func isNatural(_ setting: Any?) -> Bool {
    (setting as? NSNumber)?.boolValue ?? true
  }
}
