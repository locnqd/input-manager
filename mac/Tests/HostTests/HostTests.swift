import DeveloperKit
import InputCore
import SettingsStorage
import Synchronization
import Testing

@testable import Host

/// Every test here has its own time, so none of them waits.
struct SwitchingTests {
  @Test func nothingIsOpenUntilTheHostIsEnabled() async {
    let bench = Bench()
    await bench.host.register(PlayedTouches(player: bench.player))
    #expect(!bench.player.isOpen)
    await bench.host.setEnabled(true)
    #expect(bench.player.isOpen)
  }

  @Test func aModuleThatIsOffHoldsNothing() async {
    let bench = await Bench.running()
    bench.tap(fingers: 4, atMs: 1000)
    #expect(bench.clock.ringsAtMs != nil)

    await bench.host.setModule("played", isOn: false)
    #expect(!bench.player.isOpen)
    #expect(bench.clock.ringsAtMs == nil)
    #expect(await bench.host.scrollBlock == .nothing)
    #expect(await !bench.host.hasCore)

    // The tap that waited is gone, also after the module is on again.
    await bench.host.setModule("played", isOn: true)
    bench.clock.advance(toMs: 5000)
    #expect(bench.actions.isEmpty)
  }

  @Test func disablingClosesTheModuleAndEnablingOpensItAgain() async {
    let bench = await Bench.running()
    await bench.host.setEnabled(false)
    #expect(!bench.player.isOpen)
    await bench.host.setEnabled(true)
    #expect(bench.player.timesStarted == 2)
  }

  @Test func shutDownHasClosedEverythingWhenItReturns() async {
    let bench = await Bench.running()
    bench.host.shutDown()
    #expect(!bench.player.isOpen)
  }

  @Test func aModuleThatCannotStartSaysWhy() async {
    let bench = Bench()
    await bench.host.register(BrokenModule())
    await bench.host.setEnabled(true)
    #expect(bench.status?.modules.first?.problem == ModuleProblem("No device"))
  }

  @Test func aLateEventOfAnEarlierRunIsIgnored() async {
    let bench = Bench()
    let sends = Mutex<[Send]>([])
    await bench.host.register(LeakyModule { send in sends.withLock { $0.append(send) } })
    await bench.host.setEnabled(true)
    bench.host.restartModules()
    bench.host.settle()

    let (old, new) = sends.withLock { ($0[0], $0[1]) }
    let touch = ModuleEvent.touch(bench.report(fingers: 3, atMs: 1000))
    old.send(touch)
    bench.host.settle()
    #expect(await !bench.host.hasCore)
    new.send(touch)
    bench.host.settle()
    #expect(await bench.host.hasCore)
  }

  @Test func aModuleInTroubleGoesOnAndStartsAnewWhenAsked() async throws {
    let bench = Bench()
    let sends = Mutex<[Send]>([])
    var last: Send { sends.withLock { $0[$0.count - 1] } }
    var trouble: String? { bench.status?.modules.first?.trouble?.message }
    await bench.host.register(LeakyModule { send in sends.withLock { $0.append(send) } })
    await bench.host.setEnabled(true)
    let first = last
    first.send(.trouble(ModuleProblem("Half of it")))
    bench.host.settle()
    #expect(trouble == "Half of it" && bench.status?.modules.first?.problem == nil)

    await bench.host.setModule("leaky", isOn: true)
    #expect(trouble == nil && sends.withLock { $0.count } == 2)
    first.send(.trouble(ModuleProblem("Late")))
    bench.host.settle()
    #expect(trouble == nil)
    last.send(.trouble(ModuleProblem("Again")))
    last.send(.trouble(nil))
    bench.host.settle()
    #expect(trouble == nil)

    await bench.host.setModule("leaky", isOn: false)
    last.send(.trouble(ModuleProblem("Not undone")))
    bench.host.settle()
    #expect(trouble == "Not undone")
    await bench.host.setModule("leaky", isOn: true)
    #expect(trouble == nil)
  }
}

/// A trackpad that is not there may come back, as after waking up.
struct SecondTryTests {
  private func bench(_ device: LateModule.Device) async -> Bench {
    let bench = Bench()
    await bench.host.register(LateModule(device))
    await bench.host.setEnabled(true)
    return bench
  }

  @Test func aModuleThatCannotStartIsTriedEvery5Seconds() async {
    let device = LateModule.Device()
    let bench = await bench(device)
    bench.clock.advance(toMs: 14_999)
    #expect(device.timesTried.withLock { $0 } == 3)
    #expect(bench.status?.modules.first?.problem == ModuleProblem("No device"))

    device.isThere.withLock { $0 = true }
    bench.clock.advance(toMs: 15_000)
    #expect(bench.status?.modules.first?.problem == nil)
    // Then nothing goes on in the background.
    bench.clock.advance(toMs: 18_000)
    #expect(bench.clock.ringsAtMs == nil)
  }

  @Test func wakingUpTriesAtOnce() async {
    let device = LateModule.Device()
    let bench = await bench(device)
    device.isThere.withLock { $0 = true }
    bench.host.restartModules()
    bench.host.settle()
    #expect(bench.status?.modules.first?.problem == nil)
  }

  @Test func offMeansThatNobodyTries() async {
    let device = LateModule.Device()
    let bench = await bench(device)
    await bench.host.setModule("late", isOn: false)
    #expect(bench.clock.ringsAtMs == nil)
    await bench.host.setModule("late", isOn: true)
    #expect(bench.clock.ringsAtMs != nil)
    await bench.host.setEnabled(false)
    #expect(bench.clock.ringsAtMs == nil)
  }

  /// That is a fault of the app or of macOS, and does not go away by itself.
  @Test func aModuleThatWasSwitchedOffIsNotTriedAgain() async {
    let bench = await Bench.running()
    for step in 0..<3 {
      bench.player.touch(
        TouchReport(
          atMs: 1000 + Double(step) * 8, device: 1, fingers: 1,
          points: [Point(x: .nan, y: .nan)]))
    }
    bench.host.settle()
    bench.clock.advance(toMs: 60_000)
    #expect(!bench.player.isOpen)
    #expect(bench.player.timesStarted == 1)
  }
}

/// A Mac could name its trackpads differently each time it is asked.
struct DevicesThatAlwaysChangeTests {
  private final class Changing: Module {
    final class Count: Sendable { let starts = Mutex(0) }
    let id = "changing"
    let title = "Changing"
    private let count: Count
    init(_ count: Count) { self.count = count }
    func start(sending _: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem) {
      count.starts.withLock { $0 += 1 }
    }
    func stop() {}
    func hasOtherDevices() -> Bool { true }
  }

  @Test func theyAreOpenedAnewOnlyTenTimesAMinute() async {
    let bench = Bench()
    let count = Changing.Count()
    await bench.host.register(Changing(count))
    await bench.host.setEnabled(true)
    func starts(byMs ms: Double) -> Int {
      while let next = bench.clock.ringsAtMs, next <= ms { bench.clock.advance(toMs: next) }
      bench.clock.advance(toMs: ms)
      return count.starts.withLock { $0 }
    }
    let startMs = bench.clock.nowMs
    #expect(starts(byMs: startMs + 60_000) == 11)
    #expect(bench.status?.modules.first?.problem == nil, "what is open stays open")
    // Nothing is missed for good.
    #expect(starts(byMs: startMs + 120_000) == 21)
    // "Restart" does not have to wait.
    #expect(starts(byMs: startMs + 130_000) == 31)
    bench.host.restartModules()
    bench.host.settle()
    #expect(starts(byMs: startMs + 131_000) > 32)
  }
}

/// What the action queue needs to know, so that nothing comes out late.
struct LateActionTests {
  @Test func anActionSaysWhenItWasDue() async {
    let bench = await Bench.running()
    bench.tap(fingers: 3, atMs: 1000)
    bench.tap(fingers: 4, atMs: 2000)
    bench.clock.advance(toMs: 3000)
    #expect(bench.dueAtMs == [1064, 2422])
  }

  @Test func aTimerThatIsLateDoesNotMakeTheActionNewer() async {
    let bench = await Bench.running()
    bench.tap(fingers: 4, atMs: 1000)
    bench.clock.jump(toMs: 6000)
    bench.clock.advance(toMs: 6000)
    #expect(bench.dueAtMs == [1422])
  }

  /// The touch reaches the core before the timer does.
  @Test func aTouchThatOvertakesTheTimerDoesNotEither() async {
    let bench = await Bench.running()
    bench.tap(fingers: 4, atMs: 1000)
    bench.clock.jump(toMs: 6000)
    bench.player.touch(bench.report(fingers: 1, atMs: 6000))
    bench.host.settle()
    #expect(bench.actions == ["tap 4F x1 -> copy"])
    #expect(bench.dueAtMs == [1422])
  }

  @Test(arguments: ["module", "app", "quit"])
  func switchingOffDropsWhatWaits(what: String) async {
    let bench = await Bench.running()
    switch what {
    case "module": await bench.host.setModule("played", isOn: false)
    case "app": await bench.host.setEnabled(false)
    default: bench.host.shutDown()
    }
    #expect(bench.timesDropped == 1)
  }

  /// The clock of the Host stands still while the Mac sleeps.
  @Test func aTapDoesNotActAfterSleep() async {
    let bench = await Bench.running()
    bench.tap(fingers: 4, atMs: 1000)
    bench.host.fallAsleep()
    #expect(bench.timesDropped == 1)
    bench.clock.advance(toMs: 5000)
    #expect(bench.actions.isEmpty)
  }

  /// Some time passes between the notice and the sleep, and again until macOS
  /// says that it is over.
  @Test func allIsClosedFromTheNoticeOfSleepUntilWakingUp() async {
    let bench = await Bench.running()
    bench.host.fallAsleep()
    #expect(!bench.player.isOpen)
    bench.tap(fingers: 4, atMs: 1000)
    bench.host.setAway(true)
    bench.host.setAway(false)
    bench.change()
    #expect(!bench.player.isOpen)
    bench.clock.advance(toMs: 9000)
    #expect(bench.actions.isEmpty)

    bench.host.setAway(true)
    bench.host.restartModules()
    bench.host.settle()
    #expect(!bench.player.isOpen, "another user is there")
    bench.host.setAway(false)
    #expect(bench.player.isOpen)
    bench.tap(fingers: 4, atMs: 10_000)
    bench.clock.advance(toMs: 11_000)
    #expect(bench.actions == ["tap 4F x1 -> copy"])
  }
}

struct EventTests {
  @Test func aTapThatWaitsRunsWhenTheTimerRings() async {
    let bench = await Bench.running()
    bench.tap(fingers: 4, atMs: 1000)
    #expect(bench.actions.isEmpty)
    bench.clock.advance(toMs: 1072 + 349)
    #expect(bench.actions.isEmpty)
    bench.clock.advance(toMs: 1072 + 351)
    #expect(bench.actions == ["tap 4F x1 -> copy"])
  }

  @Test func dataThatCannotBeTrueSwitchesTheModuleOff() async {
    let bench = await Bench.running()
    for step in 0..<3 {
      bench.player.touch(
        TouchReport(
          atMs: 1000 + Double(step) * 8, device: 1, fingers: 1,
          points: [Point(x: .nan, y: .nan)]))
    }
    bench.host.settle()
    #expect(!bench.player.isOpen)
    #expect(
      bench.status?.modules.first?.problem == ModuleProblem("Touch data is not usable"))

    // The user can try it again.
    await bench.host.setModule("played", isOn: true)
    #expect(bench.player.isOpen)
    #expect(bench.status?.modules.first?.problem == nil)
  }
}

/// Whoever lets go of a core frees scrolling first, and keeps the touch that is
/// going on away from the next one.
struct NewCoreTests {
  @Test func otherSettingsFreeScrollingAtOnce() async {
    let bench = await Bench.running()
    // Nobody looks for trackpads any more.
    bench.swipeUp(fingers: 4, atMs: 4000)
    #expect(await bench.host.scrollBlock == .momentum)

    // Within the time in which the page would still roll on.
    bench.clock.advance(toMs: 4200)
    var settings = Bench.settings
    settings.block_scroll_during_swipes = false
    bench.change(to: settings)
    #expect(await bench.host.scrollBlock == .nothing)
    #expect(bench.clock.ringsAtMs == nil)

    bench.swipeUp(fingers: 4, atMs: 4400)
    #expect(await bench.host.scrollBlock == .nothing)
  }

  /// To the new core this would look like a tap of 30 ms.
  @Test(arguments: ["other settings", "a fault"])
  func theRestOfATouchRunsNothing(after reason: String) async {
    let failure = Failure()
    let bench = await Bench.running(failure: failure)
    for ms in stride(from: 1000.0, to: 1400, by: 8) { bench.touch(fingers: 3, atMs: ms) }

    if reason == "a fault" {
      failure.isDue = true
      bench.touch(fingers: 3, atMs: 1400)
    } else {
      bench.change()
    }
    bench.touch(fingers: 3, atMs: 1408)
    bench.touch(fingers: 2, atMs: 1438)
    bench.touch(fingers: 0, atMs: 1446)
    bench.clock.advance(toMs: 3000)
    #expect(bench.actions.isEmpty)

    bench.tap(fingers: 3, atMs: 3000)
    #expect(bench.actions == ["tap 3F x1 -> search_google"])
  }

  @Test func fingersThatWereDownWhenTheModuleStartedRunNothing() async {
    let bench = Bench()
    await bench.host.register(PlayedTouches(player: bench.player))
    bench.clock.advance(toMs: 1000)
    await bench.host.setEnabled(true)
    bench.tap(fingers: 3, atMs: 1050)
    #expect(bench.actions.isEmpty)
    bench.tap(fingers: 3, atMs: 1600)
    #expect(bench.actions.count == 1)
  }

  /// The fingers rest there for the 2 seconds that opening takes.
  @Test func theyAreAlsoLeftOutAfterASlowStart() async {
    let bench = Bench()
    let clock = bench.clock
    bench.clock.advance(toMs: 1000)
    await bench.host.register(
      PlayedTouches(player: bench.player, opening: { clock.jump(toMs: 3000) }))
    await bench.host.setEnabled(true)
    bench.tap(fingers: 3, atMs: 3010)
    #expect(bench.actions.isEmpty)
    bench.tap(fingers: 3, atMs: 3600)
    #expect(bench.actions.count == 1)
  }

  @Test func aTouchWhoseEndNeverCameIsForgotten() async {
    let bench = await Bench.running()
    bench.touch(fingers: 3, atMs: 1000)
    bench.change()
    bench.tap(fingers: 3, atMs: 2100)
    #expect(bench.actions.count == 1)
  }

  /// Many real touches begin with all fingers at once, so that alone does not
  /// show that they were down before.
  @Test func fingersThatLandTogetherOnANewCoreCount() async {
    let bench = await Bench.running()
    bench.change()
    bench.tap(fingers: 3, atMs: 1000)
    #expect(bench.actions.count == 1)
  }

  @Test func anotherTrackpadIsNotLeftOut() async {
    let bench = await Bench.running()
    bench.touch(fingers: 3, atMs: 1000)
    bench.change()
    bench.tap(fingers: 3, atMs: 1010, device: 2)
    #expect(bench.actions.count == 1)
  }
}

/// What the user changes in the window counts at once, and nothing comes out of
/// it.
struct ChangedSettingsTests {
  private final class Notes: Sendable {
    let lines = Mutex<[String]>([])
    func write(_ line: String) { lines.withLock { $0.append(line) } }
  }

  /// Writes down what it is told.
  private final class Listener: Module {
    let id: String
    let title = "Listener"
    private let notes: Notes
    init(_ id: String, _ notes: Notes) { (self.id, self.notes) = (id, notes) }
    func take(_ settings: SettingsSection) {
      notes.write("\(id) takes \(settings.number("speed") ?? 0)")
    }
    func start(sending _: @escaping @Sendable (ModuleEvent) -> Void) throws(ModuleProblem) {
      notes.write("\(id) starts")
    }
    func stop() { notes.write("\(id) stops") }
  }

  private func speed(_ speed: Double) -> SettingsSection {
    var section = SettingsSection()
    section.set("speed", to: speed)
    return section
  }

  @Test func eachModuleGetsItsOwnSectionBeforeItStarts() async {
    let notes = Notes()
    let bench = Bench()
    await bench.host.register(Listener("a", notes), isOn: false)
    await bench.host.register(Listener("b", notes))
    bench.host.change(
      to: HostSettings(
        isEnabled: true, modulesOn: ["a": true, "b": false, "gone": true],
        sections: ["a": speed(3), "gone": speed(4)],
        makeCore: { try GestureCore(settings: Bench.settings) },
        changeActions: { notes.write("actions change") }))
    bench.host.settle()
    #expect(notes.lines.withLock { $0 } == ["actions change", "a takes 3.0", "a starts"])
    #expect(bench.status?.modules.map(\.isOn) == [true, false])
  }

  @Test func aTapThatWaitsForASecondOneRunsNothing() async {
    let bench = await Bench.running()
    // Nobody looks for trackpads any more.
    bench.tap(fingers: 4, atMs: 4000)
    #expect(bench.clock.ringsAtMs != nil)
    let dropped = bench.timesDropped
    bench.change()
    #expect(bench.clock.ringsAtMs == nil)
    #expect(bench.timesDropped > dropped, "what waits in the action queue goes too")
    bench.clock.advance(toMs: 6000)
    #expect(bench.actions.isEmpty)
  }

  @Test func aSwipeUnderWayRunsNothing() async {
    let bench = await Bench.running()
    for step in 0...5 {
      bench.touch(fingers: 4, atMs: 1000 + Double(step) * 8, up: Float(step) * 0.02)
    }
    #expect(await bench.host.scrollBlock == .everything)
    bench.change()
    #expect(await bench.host.scrollBlock == .nothing)
    for step in 6...20 {
      bench.touch(fingers: 4, atMs: 1000 + Double(step) * 8, up: Float(step) * 0.02)
    }
    bench.touch(fingers: 0, atMs: 1200)
    #expect(bench.actions.isEmpty)
    #expect(await bench.host.scrollBlock == .nothing)
  }

  @Test func ofTwoQuickChangesTheLastOneCounts() async {
    let bench = await Bench.running()
    var settings = Bench.settings
    for action in [Action.paste, .undo] {
      settings.three_finger_taps.once = action
      let settings = settings
      bench.host.change(
        to: HostSettings(isEnabled: true, makeCore: { try GestureCore(settings: settings) }))
    }
    bench.tap(fingers: 3, atMs: 1000)
    #expect(bench.actions == ["tap 3F x1 -> undo"])
  }

  /// Else every click in the window would try a module again that was switched
  /// off for its faults.
  @Test func aModuleThatFailedStaysOffUntilItIsSwitched() async {
    let failure = Failure()
    let bench = await Bench.running(failure: failure)
    for ms in [1000.0, 1100, 1200] {
      failure.isDue = true
      bench.touch(fingers: 3, atMs: ms)
      bench.touch(fingers: 0, atMs: ms + 50)
    }
    #expect(bench.status?.modules.first?.problem != nil)
    bench.host.change(
      to: HostSettings(
        isEnabled: true, modulesOn: ["played": true],
        makeCore: { try GestureCore(settings: Bench.settings) }))
    bench.host.settle()
    #expect(bench.status?.modules.first?.problem != nil)
  }
}

struct FaultTests {
  @Test func afterAFaultScrollingIsFreeAndTheNextTouchWorks() async {
    let failure = Failure()
    let bench = await Bench.running(failure: failure)
    bench.swipeUp(fingers: 4, atMs: 1000)
    bench.actions = []
    #expect(await bench.host.scrollBlock == .momentum)

    failure.isDue = true
    bench.touch(fingers: 1, atMs: 1300)
    #expect(await bench.host.scrollBlock == .nothing)
    #expect(bench.player.isOpen)
    bench.touch(fingers: 0, atMs: 1308)

    bench.tap(fingers: 3, atMs: 1400)
    #expect(bench.actions == ["tap 3F x1 -> search_google"])
  }

  @Test func threeFaultsWithinAMinuteSwitchTheModuleOff() async {
    let failure = Failure()
    let bench = await Bench.running(failure: failure)
    for (count, ms) in [1000.0, 20_000, 59_000].enumerated() {
      #expect(bench.player.isOpen, "after \(count) faults")
      bench.clock.advance(toMs: ms)
      failure.isDue = true
      bench.tap(fingers: 3, atMs: ms)
    }
    #expect(!bench.player.isOpen)
    #expect(
      bench.status?.modules.first?.problem == ModuleProblem("Stopped after repeated faults"))
    #expect(bench.actions.isEmpty)
  }

  @Test func faultsFarApartDoNot() async {
    let failure = Failure()
    let bench = await Bench.running(failure: failure)
    for ms in stride(from: 1000.0, to: 400_000, by: 31_000) {
      bench.clock.advance(toMs: ms)
      failure.isDue = true
      bench.tap(fingers: 3, atMs: ms)
    }
    #expect(bench.player.isOpen)
  }
}
