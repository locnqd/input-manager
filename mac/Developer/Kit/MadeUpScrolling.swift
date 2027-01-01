import CoreGraphics
import MouseModule
import ScrollGate
import Synchronization

extension CGEvent {
  /// A step of a wheel, as an app gets it. `up` and `aside` count lines.
  public static func wheel(up: Int32, aside: Int32 = 0) -> CGEvent {
    CGEvent(
      scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: up, wheel2: aside,
      wheel3: 0)!
  }

  /// What two fingers on the trackpad send, or what rolls on afterwards.
  public static func trackpadScroll(up: Int32, aside: Int32 = 0, isMomentum: Bool = false)
    -> CGEvent
  {
    let event = CGEvent(
      scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: up, wheel2: aside,
      wheel3: 0)!
    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
    event.setIntegerValueField(
      isMomentum ? .scrollWheelEventMomentumPhase : .scrollWheelEventScrollPhase,
      value: Int64(isMomentum ? CGMomentumScrollPhase.continuous.rawValue : 2))
    return event
  }
}

/// "Natural scrolling" is on, whatever the Mac is set to.
public final class AlwaysNatural: ScrollDirection {
  public init() {}
  public func watch(_ tell: @escaping @Sendable (Bool) -> Void) { tell(true) }
  public func stop() {}
}

/// Stands in for the event tap of macOS. The scrolling of the Mac is not
/// touched, but what is sent goes through the very same callback.
public final class MadeUpTap: ScrollTap {
  /// The other end, for the one who scrolls.
  public final class Player: Sendable {
    fileprivate struct State {
      var watcher: ScrollWatcher?
      var isSwitchedOff = false
      var canBeOpened = true
      var isAllowed = true
      var staysOff = false
      var timesOpened = 0
      var openTaps: Set<ObjectIdentifier> = []
      var mostOpenAtOnce = 0
    }
    fileprivate let state = Mutex(State())

    public init() {}

    public var isOpen: Bool { state.withLock { $0.watcher != nil && !$0.isSwitchedOff } }
    public var timesOpened: Int { state.withLock { $0.timesOpened } }
    public var mostOpenAtOnce: Int { state.withLock { $0.mostOpenAtOnce } }
    public func forbidOpening(_ isForbidden: Bool) {
      state.withLock { $0.canBeOpened = !isForbidden }
    }
    /// The user takes the permission away, or gives it back.
    public func allow(_ isAllowed: Bool) { state.withLock { $0.isAllowed = isAllowed } }
    /// It cannot be switched on again.
    public func breakDown() { state.withLock { $0.staysOff = true } }

    /// False if the event is held back. Without a tap, all events arrive.
    @discardableResult
    public func send(_ event: CGEvent) -> Bool {
      guard let watcher = state.withLock({ $0.isSwitchedOff ? nil : $0.watcher }) else {
        return true
      }
      return Self.call(watcher, .scrollWheel, event) != nil
    }

    /// Does what macOS does with a tap that is too slow.
    public func switchOff(_ reason: CGEventType = .tapDisabledByTimeout) {
      let watcher = state.withLock { state in
        state.isSwitchedOff = true
        return state.watcher
      }
      if let watcher { _ = Self.call(watcher, reason, .wheel(up: 0)) }
    }

    private static func call(
      _ watcher: ScrollWatcher, _ type: CGEventType, _ event: CGEvent
    ) -> Unmanaged<CGEvent>? {
      withExtendedLifetime(watcher) {
        ScrollWatcher.callback(
          CGEventTapProxy(bitPattern: 1)!, type, event, Unmanaged.passUnretained(watcher).toOpaque()
        )
      }
    }
  }

  private let player: Player

  public init(player: Player) { self.player = player }

  public var isAllowed: Bool { player.state.withLock { $0.isAllowed } }

  public func open(for watcher: ScrollWatcher) -> Bool {
    player.state.withLock { state in
      guard state.canBeOpened, state.isAllowed else { return false }
      state.watcher = watcher
      state.timesOpened += 1
      state.openTaps.insert(ObjectIdentifier(self))
      state.mostOpenAtOnce = max(state.mostOpenAtOnce, state.openTaps.count)
      state.isSwitchedOff = false
      return true
    }
  }

  public func switchOn() -> Bool {
    player.state.withLock { state in
      guard state.watcher != nil, !state.staysOff else { return false }
      state.isSwitchedOff = false
      return true
    }
  }

  public func close() {
    player.state.withLock {
      $0.openTaps.remove(ObjectIdentifier(self))
      if $0.openTaps.isEmpty { $0.watcher = nil }
    }
  }
}
