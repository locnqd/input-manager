import CoreGraphics
import DeveloperKit
import Dispatch
import Host
import InputCore
import MouseModule
import ScrollGate
import Synchronization
import Testing

private final class Hang: Sendable {
  private let begun = DispatchSemaphore(value: 0)
  private let over = DispatchSemaphore(value: 0)
  func begins() { begun.wait() }
  func end() { over.signal() }
  func hang() {
    begun.signal()
    over.wait()
  }
}

private final class HangingModule: Module {
  let id = "hanging"
  let title = "Hanging"
  private let hang: Hang
  init(_ hang: Hang) { self.hang = hang }
  func start(sending _: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem) {
    hang.hang()
  }
  func stop() {}
}

/// Modules, Host, core and gate, as in the app. Only the ends are made up: the
/// trackpad, the event tap and the clock.
private struct PathBench {
  let clock = ManualClock(startingAtMs: 10_000)
  let touches = PlayedTouches.Player()
  let scrolling = MadeUpTap.Player()
  let host: Host
  private let status = Status()

  private final class Status: Sendable {
    let latest = Mutex<HostStatus?>(nil)
  }
  var scrollProblem: ModuleProblem? { status.latest.withLock { $0?.scrollProblem } }

  static var settings: Settings {
    var settings = GestureCore.defaultSettings
    settings.four_finger_swipes = SwipeGroup(enabled: true, up: .newTab, down: .none)
    return settings
  }

  init(mouse: Bool = false) async {
    let (clock, scrolling, status) = (clock, scrolling, status)
    host = Host(
      clock: clock, makeCore: { try GestureCore(settings: Self.settings) },
      runAction: { _, _, _ in },
      scrollGate: ScrollGate(clock: clock, makeTap: { MadeUpTap(player: scrolling) }),
      statusChanged: { new in status.latest.withLock { $0 = new } })
    await host.register(PlayedTouches(player: touches, needs: .heldBack))
    await host.register(MouseModule(direction: AlwaysNatural()), isOn: mouse)
    await host.setEnabled(true)
    host.settle()
    // The Host leaves out fingers that were down before.
    clock.advance(toMs: 20_000)
  }

  func setModule(_ id: String, isOn: Bool) async {
    await host.setModule(id, isOn: isOn)
    host.settle()
  }

  func touch(_ fingers: Int, atMs: Double, up: Float = 0) {
    clock.advance(toMs: atMs)
    let points = (0..<fingers).map { Point(x: 0.3 + Float($0) * 0.1, y: 0.4 + up) }
    touches.touch(
      TouchReport(atMs: atMs, device: 1, fingers: Int32(fingers), points: points))
    host.settle()
  }

  /// Four fingers go up and lift. The last report with four is at `atMs` + 80.
  func swipe(atMs: Double) {
    for step in 0...10 { touch(4, atMs: atMs + Double(step) * 8, up: Float(step) * 0.02) }
    touch(0, atMs: atMs + 88)
  }

  var fingersScroll: Bool { scrolling.send(.trackpadScroll(up: 5)) }
  var itRollsOn: Bool { scrolling.send(.trackpadScroll(up: 5, isMomentum: true)) }
  var wheelIsTurned: Bool {
    let event = CGEvent.wheel(up: 1)
    scrolling.send(event)
    return event.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -1
  }
}

struct WholePathTests {
  @Test func aSwipeHoldsBackScrollingAndWhatRollsOn() async {
    let bench = await PathBench()
    #expect(bench.fingersScroll)
    bench.touch(4, atMs: 20_000)
    #expect(!bench.fingersScroll)
    bench.swipe(atMs: 20_008)
    #expect(bench.fingersScroll)
    #expect(!bench.itRollsOn)
    bench.clock.advance(toMs: 20_088 + 1999)
    #expect(!bench.itRollsOn)
    bench.clock.advance(toMs: 20_088 + 2000)
    #expect(bench.itRollsOn)
  }

  @Test func aNewTouchFreesWhatRollsOn() async {
    let bench = await PathBench()
    bench.swipe(atMs: 20_000)
    bench.touch(2, atMs: 20_200)
    #expect(!bench.fingersScroll, "for 30 ms it could become a swipe")
    bench.touch(2, atMs: 20_230)
    #expect(bench.fingersScroll)
    #expect(bench.itRollsOn)
  }

  @Test func aLongRestIsHeldBackAllTheTime() async {
    let bench = await PathBench()
    for report in 0..<1000 {
      bench.touch(4, atMs: 20_000 + Double(report) * 8)
      #expect(!bench.fingersScroll)
    }
  }

  /// The Host stands still and nobody ever frees the gate.
  @Test func aStuckHostDoesNotKeepScrollingBack() async {
    let bench = await PathBench()
    bench.touch(4, atMs: 20_000)
    let hang = Hang()
    let host = bench.host
    Task { await host.register(HangingModule(hang)) }
    hang.begins()
    #expect(!bench.fingersScroll)
    bench.clock.jump(toMs: 20_999)
    #expect(!bench.fingersScroll)
    bench.clock.jump(toMs: 21_000)
    #expect(bench.fingersScroll)
    #expect(bench.itRollsOn)
    hang.end()
    host.settle()
  }

  /// The Host hears of the touches only when they are long over.
  @Test func aLateHostHoldsBackNothingForOldTouches() async {
    let bench = await PathBench()
    let hang = Hang()
    let host = bench.host
    Task { await host.register(HangingModule(hang)) }
    hang.begins()
    for step in 0...10 {
      let points = (0..<4).map {
        Point(x: 0.3 + Float($0) * 0.1, y: 0.4 + Float(step) * 0.02)
      }
      bench.touches.touch(
        TouchReport(atMs: 20_000 + Double(step) * 8, device: 1, fingers: 4, points: points))
    }
    bench.clock.jump(toMs: 23_000)
    hang.end()
    host.settle()
    #expect(bench.fingersScroll)
    #expect(bench.itRollsOn)
  }

  @Test func switchingOffInTheMiddleFreesScrolling() async {
    let bench = await PathBench(mouse: true)
    bench.touch(4, atMs: 20_000)
    #expect(!bench.fingersScroll)
    await bench.setModule("played", isOn: false)
    #expect(bench.scrolling.isOpen, "the mouse still needs it")
    #expect(bench.fingersScroll)
    #expect(bench.itRollsOn)
  }

  @Test func otherSettingsInTheMiddleFreeScrolling() async {
    let bench = await PathBench()
    bench.touch(4, atMs: 20_000)
    #expect(!bench.fingersScroll)
    var settings = PathBench.settings
    settings.four_finger_swipes.enabled = false
    bench.host.change(
      to: HostSettings(
        isEnabled: true, makeCore: { [settings] in try GestureCore(settings: settings) }))
    bench.host.settle()
    #expect(bench.fingersScroll)
    bench.touch(4, atMs: 20_008)
    #expect(bench.fingersScroll)
  }

  @Test func theGateIsOpenOnlyWhileAModuleNeedsIt() async {
    let bench = await PathBench()
    #expect(bench.scrolling.isOpen)
    #expect(!bench.wheelIsTurned, "the mouse is off")
    await bench.setModule("mouse", isOn: true)
    #expect(bench.wheelIsTurned)
    await bench.setModule("played", isOn: false)
    #expect(bench.wheelIsTurned)
    await bench.setModule("mouse", isOn: false)
    #expect(!bench.scrolling.isOpen)
    await bench.setModule("mouse", isOn: true)
    #expect(bench.scrolling.isOpen)
    await bench.host.setEnabled(false)
    #expect(!bench.scrolling.isOpen)
  }

  @Test func itOpensAnewAfterTheMacSlept() async {
    let bench = await PathBench(mouse: true)
    bench.host.restartModules()
    bench.host.settle()
    bench.host.settle()
    #expect(bench.scrolling.isOpen)
    #expect(bench.wheelIsTurned)
  }

  @Test func givingUpIsToldAndCanBeTriedAgain() async {
    let bench = await PathBench()
    for _ in 1...3 { bench.scrolling.switchOff() }
    bench.host.settle()
    #expect(bench.scrollProblem != nil)
    #expect(!bench.scrolling.isOpen)
    // Touches still arrive, and scrolling stays untouched.
    bench.touch(4, atMs: 20_000)
    #expect(bench.touches.isOpen)
    #expect(bench.fingersScroll)

    await bench.host.setEnabled(false)
    await bench.host.setEnabled(true)
    bench.host.settle()
    #expect(bench.scrollProblem == nil)
    #expect(bench.scrolling.isOpen)
  }
}

/// The gate that macOS refuses, and the Host that nobody shut down.
struct GateComesBackTests {
  /// Right after the permission was granted, macOS may say no for a moment.
  @Test func aRefusedGateIsTriedAgainByItself() async {
    let bench = await PathBench()
    await bench.host.setEnabled(false)
    bench.scrolling.forbidOpening(true)
    await bench.host.setEnabled(true)
    bench.host.settle()
    bench.host.settle()
    #expect(bench.scrollProblem != nil)
    bench.clock.advance(toMs: bench.clock.nowMs + 2100)
    bench.host.settle()
    #expect(bench.scrollProblem != nil)
    bench.scrolling.forbidOpening(false)
    bench.clock.advance(toMs: bench.clock.nowMs + 2100)
    bench.host.settle()
    #expect(bench.scrolling.isOpen)
    #expect(bench.scrollProblem == nil)
    bench.host.shutDown()
  }

  @Test func itIsNotTriedForEver() async {
    let bench = await PathBench()
    await bench.host.setEnabled(false)
    bench.scrolling.forbidOpening(true)
    await bench.host.setEnabled(true)
    bench.host.settle()
    for _ in 1...5 {
      bench.clock.advance(toMs: bench.clock.nowMs + 2100)
      bench.host.settle()
    }
    bench.scrolling.forbidOpening(false)
    bench.clock.advance(toMs: bench.clock.nowMs + 60_000)
    bench.host.settle()
    #expect(!bench.scrolling.isOpen)
    #expect(bench.scrollProblem != nil)
    await bench.host.openScrollGateAgain()
    #expect(bench.scrolling.isOpen)
    bench.host.shutDown()
  }

  @Test func aHostThatIsFreedClosesEverything() async throws {
    let (touches, scrolling) = (PlayedTouches.Player(), MadeUpTap.Player())
    var host: Host? = Host(
      makeCore: { try GestureCore(settings: PathBench.settings) }, runAction: { _, _, _ in },
      scrollGate: ScrollGate(makeTap: { MadeUpTap(player: scrolling) }))
    await host?.register(PlayedTouches(player: touches, needs: .heldBack))
    await host?.setEnabled(true)
    host?.settle()
    host?.settle()
    #expect(scrolling.isOpen)
    host = nil
    for _ in 1...200 where scrolling.isOpen { try await Task.sleep(for: .milliseconds(10)) }
    #expect(!scrolling.isOpen)
  }
}
