import CoreGraphics
import DeveloperKit
import Foundation
import Host
import Synchronization

/// Sends made-up scroll events and hears which of them arrive. Each one carries
/// a mark, so that what the user scrolls meanwhile is never counted.
///
/// `obstacle` is asked right before each event. At the first obstacle the stream
/// is over: nothing is sent any more.
final class ScrollStream: Sendable {
  struct Arrival: Equatable {
    var delayMs: Double
    /// 1 for up, -1 for down.
    var way: Int
  }

  private struct State {
    var sentAtMs: [Double] = []
    var arrivals: [Int: Arrival] = [:]
    var stoppedBecause: String?
    var realWheel: RealWheel?
  }

  private static let mark: Int64 = 0x1A7E << 32

  private let clock = SystemClock()
  private let obstacle: @Sendable () -> String?
  private let post: @Sendable (CGEvent) -> Void
  private let state = Mutex(State())

  init(
    obstacle: @escaping @Sendable () -> String?, post: @escaping @Sendable (CGEvent) -> Void
  ) {
    self.obstacle = obstacle
    self.post = post
  }

  var sentCount: Int { state.withLock { $0.sentAtMs.count } }
  var stoppedBecause: String? { state.withLock { $0.stoppedBecause } }
  /// The first step of a wheel that the run did not send itself.
  var realWheel: RealWheel? { state.withLock { $0.realWheel } }

  /// Returns the number of the event, or nil if it was not sent.
  @discardableResult
  func send(_ event: CGEvent) -> Int? {
    guard stoppedBecause == nil else { return nil }
    if let obstacle = obstacle() {
      state.withLock { $0.stoppedBecause = obstacle }
      return nil
    }
    let number = state.withLock { state in
      state.sentAtMs.append(clock.nowMs)
      return state.sentAtMs.count - 1
    }
    event.setIntegerValueField(.eventSourceUserData, value: Self.mark + Int64(number))
    // Again, because what came before took a moment.
    state.withLock { $0.sentAtMs[number] = clock.nowMs }
    post(event)
    return number
  }

  /// To be called with every scroll event that passes, whoever sent it.
  func arrived(_ event: CGEvent) {
    let nowMs = clock.nowMs
    let number = Int(event.getIntegerValueField(.eventSourceUserData) - Self.mark)
    let lines = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
    let pixels = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
    state.withLock { state in
      guard state.sentAtMs.indices.contains(number) else {
        if state.realWheel == nil { state.realWheel = RealWheel(event) }
        return
      }
      state.arrivals[number] = Arrival(
        delayMs: nowMs - state.sentAtMs[number], way: Int((lines != 0 ? lines : pixels).signum()))
    }
  }

  func arrival(of number: Int?) -> Arrival? {
    guard let number else { return nil }
    return state.withLock { $0.arrivals[number] }
  }

  /// Waits until all of them arrived, but not longer than `mostMs`.
  func wait(for numbers: [Int?], mostMs: Double) {
    let endMs = clock.nowMs + mostMs
    while numbers.contains(where: { arrival(of: $0) == nil }), clock.nowMs < endMs {
      Thread.sleep(forTimeInterval: 0.001)
    }
  }
}

/// Which of the fields that came with macOS 27 a mouse wheel fills. Only a real
/// one can tell, and the gate has to turn them too.
struct RealWheel: Equatable, CustomStringConvertible {
  var fillsRaw: Bool
  var fillsAccelerated: Bool

  /// Nil if the event is not a step of a wheel.
  init?(_ event: CGEvent) {
    guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else { return nil }
    let fills = { (fields: [CGEventField]) in
      fields.contains { event.getDoubleValueField($0) != 0 }
    }
    fillsRaw = fills([.scrollWheelEventRawDeltaAxis1, .scrollWheelEventRawDeltaAxis2])
    fillsAccelerated = fills([
      .scrollWheelEventAcceleratedDeltaAxis1, .scrollWheelEventAcceleratedDeltaAxis2,
    ])
  }

  var description: String {
    "raw \(fillsRaw ? "filled" : "empty"), accelerated \(fillsAccelerated ? "filled" : "empty")"
  }
}

/// What happens to each kind of scrolling at one moment. Everything is sent
/// upwards.
struct ScrollLook: Equatable, CustomStringConvertible {
  enum Fate: String {
    case arrives, turned, held
  }
  var fingers: Fate
  var rollingOn: Fate
  var wheel: Fate

  /// Far longer than an event takes, so what has not arrived is held back.
  private static let mostMs = 150.0

  static let free = ScrollLook(fingers: .arrives, rollingOn: .arrives, wheel: .arrives)
  static let freeAndTurned = ScrollLook(fingers: .arrives, rollingOn: .arrives, wheel: .turned)
  static let allHeld = ScrollLook(fingers: .held, rollingOn: .held, wheel: .turned)
  static let momentumHeld = ScrollLook(fingers: .arrives, rollingOn: .held, wheel: .turned)

  init(fingers: Fate, rollingOn: Fate, wheel: Fate) {
    self.fingers = fingers
    self.rollingOn = rollingOn
    self.wheel = wheel
  }

  init(through stream: ScrollStream) {
    let numbers = [
      CGEvent.trackpadScroll(up: 5), .trackpadScroll(up: 5, isMomentum: true), .wheel(up: 1),
    ].map { stream.send($0) }
    stream.wait(for: numbers, mostMs: Self.mostMs)
    let fates = numbers.map { number -> Fate in
      guard let arrival = stream.arrival(of: number) else { return .held }
      return arrival.way < 0 ? .turned : .arrives
    }
    self.init(fingers: fates[0], rollingOn: fates[1], wheel: fates[2])
  }

  var description: String {
    "fingers \(fingers.rawValue), rolling on \(rollingOn.rawValue), wheel \(wheel.rawValue)"
  }
}
