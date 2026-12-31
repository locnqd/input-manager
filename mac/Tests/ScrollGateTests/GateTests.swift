import CoreGraphics
import DeveloperKit
import Host
import InputCore
import Synchronization
import Testing

@testable import ScrollGate

/// The gate alone, told directly what to do.
private struct GateBench {
  let clock = ManualClock(startingAtMs: 1000)
  let scrolling = MadeUpTap.Player()
  let gate: ScrollGate
  let news = News()

  final class News: Sendable {
    private let all = Mutex<[String]>([])
    var seen: [String] { all.withLock { $0 } }
    func add(_ news: ScrollGateNews) {
      let text =
        switch news {
        case .switchedOnAgain(let count): "on again \(count)"
        case .gaveUp(let problem):
          problem.message.contains("no longer lets") ? "not allowed" : "gave up"
        }
      all.withLock { $0.append(text) }
    }
  }

  init(isOpen: Bool = true) throws {
    let scrolling = scrolling
    gate = ScrollGate(clock: clock, makeTap: { MadeUpTap(player: scrolling) })
    if isOpen { try open() }
  }

  func open() throws { try gate.open(telling: news.add) }

  /// Which of these arrive: fingers scroll, it rolls on, a wheel turns.
  var arrives: [Bool] {
    [
      scrolling.send(.trackpadScroll(up: 5)),
      scrolling.send(.trackpadScroll(up: 5, isMomentum: true)),
      scrolling.send(.wheel(up: 1)),
    ]
  }
}

struct HoldingBackTests {
  @Test func eachKindHoldsBackItsOwn() throws {
    let bench = try GateBench()
    #expect(bench.arrives == [true, true, true])
    bench.gate.hold(.everything, untilMs: 2000)
    #expect(bench.arrives == [false, false, true], "a wheel is never held back")
    bench.gate.hold(.momentum, untilMs: 2000)
    #expect(bench.arrives == [true, false, true])
    bench.gate.hold(.nothing, untilMs: 0)
    #expect(bench.arrives == [true, true, true])
  }

  @Test(arguments: [ScrollBlock.everything, .momentum])
  func eachBlockEndsByItself(block: ScrollBlock) throws {
    let bench = try GateBench()
    bench.gate.hold(block, untilMs: 1500)
    bench.clock.advance(toMs: 1499)
    #expect(bench.arrives.contains(false))
    bench.clock.advance(toMs: 1500)
    #expect(bench.arrives == [true, true, true])
  }

  @Test(arguments: [1e9, Double.infinity])
  func noBlockLastsLongerThanFiveSeconds(untilMs: Double) throws {
    let bench = try GateBench()
    bench.gate.hold(.everything, untilMs: untilMs)
    bench.clock.advance(toMs: 5999)
    #expect(bench.arrives == [false, false, true])
    bench.clock.advance(toMs: 6000)
    #expect(bench.arrives == [true, true, true])
  }

  @Test(arguments: [-5, 0, 1000, Double.nan, -Double.infinity])
  func anEndThatIsOverHoldsBackNothing(untilMs: Double) throws {
    let bench = try GateBench()
    bench.gate.hold(.everything, untilMs: 2000)
    bench.gate.hold(.everything, untilMs: untilMs)
    #expect(bench.arrives == [true, true, true])
  }
}

struct TurningTests {
  @Test func onlyTheWheelIsTurned() throws {
    let bench = try GateBench()
    bench.gate.turnWheel(true)
    let wheel = CGEvent.wheel(up: 3, aside: -2)
    bench.scrolling.send(wheel)
    #expect(wheel.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -3)
    #expect(wheel.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 2)

    for isMomentum in [false, true] {
      let event = CGEvent.trackpadScroll(up: 30, aside: 20, isMomentum: isMomentum)
      let before = event.data
      #expect(bench.scrolling.send(event))
      #expect(event.data == before)
    }

    bench.gate.turnWheel(false)
    let other = CGEvent.wheel(up: 3)
    bench.scrolling.send(other)
    #expect(other.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 3)
  }

  @Test func theWheelTurnsAlsoWhileTheTrackpadIsHeldBack() throws {
    let bench = try GateBench()
    bench.gate.turnWheel(true)
    bench.gate.hold(.everything, untilMs: 2000)
    let wheel = CGEvent.wheel(up: 3)
    #expect(bench.scrolling.send(wheel))
    #expect(wheel.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -3)
  }
}

/// macOS switches a tap off that lets it wait.
struct SwitchedOffTests {
  @Test(arguments: [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput])
  func itIsSwitchedOnAgainAndCounted(reason: CGEventType) throws {
    let bench = try GateBench()
    bench.scrolling.switchOff(reason)
    #expect(bench.scrolling.isOpen)
    #expect(bench.news.seen == ["on again 1"])
  }

  @Test func theThirdTimeWithinAMinuteItGivesUp() throws {
    let bench = try GateBench()
    bench.gate.hold(.everything, untilMs: 5000)
    for _ in 1...3 { bench.scrolling.switchOff() }
    #expect(bench.news.seen == ["on again 1", "on again 2", "gave up"])
    #expect(!bench.scrolling.isOpen)
    #expect(bench.arrives == [true, true, true])
  }

  /// Never three times within a minute, but again and again.
  @Test(arguments: [30_001, 60_001, 14_400_000] as [Double])
  func aFaultThatComesBackSlowlyEndsAsWell(everyMs: Double) throws {
    let bench = try GateBench()
    for time in 1...1000 where bench.scrolling.isOpen {
      bench.clock.advance(toMs: Double(time) * everyMs + 1000)
      bench.scrolling.switchOff()
    }
    #expect(!bench.scrolling.isOpen)
    #expect(bench.news.seen == (1...5).map { "on again \($0)" } + ["gave up"])
  }

  /// Such as twice each time the Mac wakes up.
  @Test func singleTimesAreSurvivedForEver() throws {
    let bench = try GateBench()
    for day in 1...30 {
      bench.clock.advance(toMs: Double(day) * 24 * 3_600_001)
      for _ in 1...2 { bench.scrolling.switchOff() }
      #expect(bench.scrolling.isOpen)
    }
    #expect(!bench.news.seen.contains("gave up"))
  }

  /// A tap that is on without the permission would hold up all scrolling.
  @Test func withoutThePermissionItIsNotSwitchedOnAgain() throws {
    let bench = try GateBench()
    bench.scrolling.allow(false)
    bench.scrolling.switchOff()
    #expect(!bench.scrolling.isOpen)
    #expect(bench.news.seen == ["not allowed"])
  }

  @Test func ifItStaysOffItGivesUpAtOnce() throws {
    let bench = try GateBench()
    bench.scrolling.breakDown()
    bench.scrolling.switchOff()
    #expect(bench.news.seen == ["gave up"])
  }

  @Test func afterClosingNothingSwitchesItOnAgain() throws {
    let bench = try GateBench()
    bench.gate.close()
    bench.scrolling.switchOff(.tapDisabledByUserInput)
    #expect(!bench.scrolling.isOpen)
    #expect(bench.news.seen.isEmpty)
  }

  @Test func aTapThatIsNotAllowedIsAProblem() throws {
    let bench = try GateBench(isOpen: false)
    bench.scrolling.forbidOpening(true)
    #expect(throws: ModuleProblem.self) { try bench.open() }
    bench.scrolling.forbidOpening(false)
    try bench.open()
    #expect(bench.scrolling.isOpen)
  }
}
