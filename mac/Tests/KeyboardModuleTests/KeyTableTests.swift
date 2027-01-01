import DeveloperKit
import Foundation
import InputCore
import SettingsStorage
import Synchronization
import Testing

import class Host.Host
import struct Host.HostSettings
import struct Host.HostStatus

@testable import KeyboardModule

/// The module in a real Host, with made-up keyboards.
final class KeyBench: Sendable {
  let system: MadeUpKeyboards
  let testFolder: TestFolder
  let clock = ManualClock()
  let tables: KeyTables
  let host: Host
  private let lines: Log
  private let isOn = Mutex(true)

  final class Log: Sendable {
    let lines = Mutex<[String]>([])
    let status = Mutex<HostStatus?>(nil)
  }

  static let office = MadeUpKeyboards.Keyboard("Office", vendor: 0x1111, product: 0x22)
  static let builtIn = MadeUpKeyboards.Keyboard("Apple", vendor: 0, product: 0, isBuiltIn: true)
  static let officeID = "1111:0022"

  init(_ system: MadeUpKeyboards = MadeUpKeyboards(), folder: TestFolder = TestFolder()) async {
    (self.system, testFolder) = (system, folder)
    let log = Log()
    lines = log
    tables = KeyTables(folder: folder.url, system: system) { line in
      log.lines.withLock { $0.append(line) }
    }
    host = Host(
      clock: clock, makeCore: { try GestureCore(settings: GestureCore.defaultSettings) },
      runAction: { _, _, _ in }, dropActions: {},
      statusChanged: { status in log.status.withLock { $0 = status } },
      log: { line in log.lines.withLock { $0.append(line) } })
    await host.register(KeyboardModule(tables: tables), isOn: false)
  }

  var log: [String] { lines.lines.withLock { $0 } }
  var trouble: String? { lines.status.withLock { $0 }?.modules.first?.trouble?.message }

  /// As the settings file would say it.
  func wish(_ changes: [String: [String: String]], isOn: Bool = true) {
    self.isOn.withLock { $0 = isOn }
    var section = SettingsSection()
    for (id, keys) in changes {
      for (from, to) in keys {
        section[section: "key_changes"][section: "keyboards"][section: id][section: "keys"].set(
          from, to: to)
      }
    }
    host.change(
      to: HostSettings(
        isEnabled: true, modulesOn: ["keyboard": isOn], sections: ["keyboard": section],
        makeCore: { try GestureCore(settings: GestureCore.defaultSettings) }))
    settle()
  }

  func settle() {
    for _ in 1...3 { host.settle() }
    tables.settle()
    host.settle()
  }

  /// Time for the looks after a keyboard came.
  func wait() {
    settle()
    for _ in 1...4 {
      clock.advance(toMs: clock.nowMs + 1000)
      settle()
    }
  }

  func counts(_ number: UInt64) -> Set<KeyLine> { Set(system.keyboard(number)?.counts ?? []) }
}

private let swap = ["left_command": "left_option", "left_option": "left_command"]
private let swapped: Set = [
  Key.line("left_command", "left_option"), Key.line("left_option", "left_command"),
]
private let office = KeyBench.officeID

struct KeyTableTests {
  @Test func onlyTheChosenKeyboardChanges() async {
    let bench = await KeyBench()
    let first = bench.system.plugIn(KeyBench.office)
    let second = bench.system.plugIn(KeyBench.office)
    let builtIn = bench.system.plugIn(KeyBench.builtIn)
    let nameless = bench.system.plugIn(.init("Nameless", vendor: 0, product: 0))
    bench.wish([office: swap])
    #expect(bench.counts(first) == swapped && bench.counts(second) == swapped)
    #expect(bench.counts(builtIn).isEmpty && bench.counts(nameless).isEmpty)
    #expect(bench.trouble == nil)
    bench.wish([office: swap, "built_in": ["caps_lock": "escape"]])
    #expect(bench.counts(builtIn) == [Key.line("caps_lock", "escape")])
  }

  enum End: CaseIterable { case switchedOff, quit, otherUser, asleep, removed, allOff }

  @Test(arguments: End.allCases) func theKeysComeBack(end: End) async {
    let bench = await KeyBench()
    let others = [Key.line("f5", "f6")]
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.system.setTable(others, of: keyboard)
    bench.wish([office: swap])
    #expect(bench.counts(keyboard) == swapped.union(others))
    switch end {
    case .switchedOff: bench.wish([office: swap], isOn: false)
    case .quit: bench.host.shutDown()
    case .otherUser: bench.host.setAway(true)
    case .asleep: bench.host.fallAsleep()
    case .removed: bench.wish([:])
    case .allOff: await bench.host.setEnabled(false)
    }
    #expect(bench.system.keyboard(keyboard)?.counts == others)
    #expect(
      !FileManager.default.fileExists(
        atPath: bench.testFolder.url.appending(path: "changed-keys.json").path))
    switch end {
    case .otherUser: bench.host.setAway(false)
    case .asleep: bench.host.restartModules()
    default: return
    }
    bench.settle()
    #expect(bench.counts(keyboard) == swapped.union(others))
  }

  @Test func aKeyboardThatComesBackIsChangedAgain() async {
    let bench = await KeyBench()
    let first = bench.system.plugIn(KeyBench.office)
    let builtIn = bench.system.plugIn(KeyBench.builtIn)
    bench.wish([office: swap, "built_in": swap])
    let before = bench.system.tablesSet
    bench.system.unplug(first)
    bench.wait()
    let second = bench.system.plugIn(KeyBench.office)
    #expect(bench.counts(second).isEmpty)
    bench.wait()
    #expect(bench.counts(second) == swapped && bench.counts(builtIn) == swapped)
    #expect(bench.system.tablesSet == before + 1, "the other one is left in peace")
  }

  @Test func whatAnotherProgramChangesMeanwhileStays() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.wish([office: swap])
    let other = Key.line("f5", "f6")
    bench.system.setTable(Array(swapped) + [other], of: keyboard)
    bench.wish([office: ["caps_lock": "escape"]])
    #expect(bench.counts(keyboard) == [Key.line("caps_lock", "escape"), other])
    bench.host.shutDown()
    #expect(bench.counts(keyboard) == [other])
  }

  /// The second run finds what the first one left.
  @Test(arguments: [true, false]) func afterACrashTheOldOnesGo(isOn: Bool) async {
    let system = MadeUpKeyboards()
    let folder = TestFolder()
    let keyboard = system.plugIn(KeyBench.office)
    let other = Key.line("f5", "f6")
    system.setTable([other], of: keyboard)
    let crashed = await KeyBench(system, folder: folder)
    crashed.wish([office: swap])

    let next = await KeyBench(system, folder: folder)
    next.wish([office: ["caps_lock": "escape"]], isOn: isOn)
    #expect(next.counts(keyboard) == (isOn ? [other, Key.line("caps_lock", "escape")] : [other]))
  }

  /// The numbers of the services begin anew with the Mac.
  @Test func afterARestartOfTheMacNothingIsTakenForOurs() async {
    let folder = TestFolder()
    let before = MadeUpKeyboards()
    before.plugIn(KeyBench.office)
    await KeyBench(before, folder: folder).wish([office: swap])

    let system = MadeUpKeyboards(startOfTheMac: "second")
    let keyboard = system.plugIn(KeyBench.office)
    system.setTable(Array(swapped), of: keyboard)
    await KeyBench(system, folder: folder).wish([:])
    #expect(Set(system.keyboard(keyboard)?.counts ?? []) == swapped)
  }

  @Test func aRefusalIsToldAndTheOthersGoOn() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.system.refuseTables(true)
    bench.wish([office: swap])
    #expect(bench.trouble == "Office: macOS refused the changes")
    // A name such as "Anna's Keyboard" is nobody else's business.
    #expect(!bench.log.contains { $0.contains("Office") })
    #expect(bench.log.contains("keyboard: a part does not work"))
    bench.system.refuseTables(false)
    await bench.host.setModule("keyboard", isOn: true)
    bench.settle()
    #expect(bench.trouble == nil && bench.counts(keyboard) == swapped)
  }

  enum Failure: CaseIterable { case refusal, emptyPromise, noAnswer, emptyList }

  /// The note stays as long as the lines do.
  @Test(arguments: Failure.allCases)
  func whatMacOSDoesNotGiveBackIsTriedAgain(failure: Failure) async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    let note = bench.testFolder.url.appending(path: "changed-keys.json").path
    func fail(_ fails: Bool) {
      switch failure {
      case .refusal: bench.system.refuseTables(fails)
      case .emptyPromise: bench.system.forgetTables(fails)
      case .noAnswer: bench.system.beSilent(fails)
      case .emptyList: bench.system.listNothing(fails)
      }
    }
    bench.wish([office: swap])
    fail(true)
    bench.wish([office: swap], isOn: false)
    #expect(bench.trouble == "macOS has not given the changed keys back yet")
    #expect(bench.tables.looksAgain && FileManager.default.fileExists(atPath: note))
    #expect(bench.counts(keyboard) == swapped)
    bench.tables.lookAgain()
    bench.settle()
    #expect(bench.trouble != nil)

    fail(false)
    bench.tables.lookAgain()
    bench.settle()
    #expect(bench.trouble == nil && bench.counts(keyboard).isEmpty)
    #expect(!bench.tables.looksAgain && !FileManager.default.fileExists(atPath: note))
  }

  @Test func onQuittingItIsTriedAgainAtOnce() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.wish([office: swap])
    bench.system.refuseTables(times: 1)
    bench.host.shutDown()
    #expect(bench.counts(keyboard).isEmpty)
  }

  /// It would stay on, and no key could switch it off.
  @Test func capsLockGoesOffWhenItBecomesAnotherKey() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    var isOn: Bool? { bench.system.keyboard(keyboard)?.isCapsLockOn }
    bench.system.pressCapsLock(of: keyboard)
    bench.wish([office: swap])
    #expect(isOn == true, "none of our business")
    bench.wish([office: ["caps_lock": "escape"]])
    #expect(isOn == false)
    // A field waits, and the user cancels at "Press Caps Lock once more".
    bench.tables.setPaused(true)
    bench.tables.settle()
    bench.system.pressCapsLock(of: keyboard)
    bench.tables.setPaused(false)
    bench.tables.settle()
    #expect(isOn == false)
    // Another key may be Caps Lock now.
    bench.system.pressCapsLock(of: keyboard)
    bench.wish([office: ["caps_lock": "escape", "f1": "caps_lock"]])
    #expect(isOn == true)
  }

  /// Else a crash would leave them for good.
  @Test func withoutANoteNothingNewIsChanged() async throws {
    let folder = TestFolder()
    // A file where the folder should be.
    try Data().write(to: folder.url)
    let bench = await KeyBench(folder: folder)
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.wish([office: swap])
    #expect(bench.counts(keyboard).isEmpty)
    #expect(bench.trouble == "Office: the changes cannot be noted down")
  }

  @Test func aTableThatNobodyUnderstandsIsLeftAlone() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.system.setTable(nil, of: keyboard)
    bench.wish([office: swap])
    #expect(bench.system.tablesSet == 0)
    #expect(bench.trouble == "Office: another program is in the way")
  }

  @Test func whenMacOSListsNothingItIsSaid() async {
    let bench = await KeyBench()
    bench.system.beSilent(true)
    bench.wish([office: swap])
    #expect(bench.trouble == "macOS does not say which keyboards there are")
  }

  @Test func whileAFieldWaitsTheKeysAreAsTheyWere() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.wish([office: swap])
    bench.tables.setPaused(true)
    bench.tables.settle()
    #expect(bench.counts(keyboard).isEmpty)
    // Also for one that comes just then.
    let second = bench.system.plugIn(KeyBench.office)
    bench.wait()
    #expect(bench.counts(second).isEmpty)
    bench.tables.setPaused(false)
    bench.tables.settle()
    #expect(bench.counts(keyboard) == swapped && bench.counts(second) == swapped)
  }

  @Test func theLogTellsNoKeys() async {
    let bench = await KeyBench()
    bench.system.plugIn(KeyBench.office)
    bench.wish([office: ["left_command": "left_option", "q": "w"]])
    bench.system.refuseTables(true)
    bench.wish([office: ["q": "w"]])
    bench.wish([:], isOn: false)
    #expect(bench.log.contains("Input Monitoring: not decided yet"))
    for word in ["command", "option", "Q", "W", "0x", "left"] {
      #expect(!bench.log.joined(separator: "\n").contains(word), "\(word)")
    }
  }
}

/// Letters, digits and the like need a permission of macOS.
struct InputMonitoringTests {
  private static let both = ["caps_lock": "escape", "q": "w"]
  private let free = Key.line("caps_lock", "escape")
  private let letter = Key.line("q", "w")

  @Test(arguments: [InputMonitoring.notDecided, .refused])
  func withoutItTheFreeKeysCountAndTheRestWaits(answer: InputMonitoring) async {
    let bench = await KeyBench()
    bench.system.allow(answer)
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.wish([office: Self.both])
    #expect(bench.counts(keyboard) == [free])
    #expect(bench.trouble == "1 key needs Input Monitoring")
    bench.wait()
    bench.host.restartModules()
    bench.settle()
    #expect(bench.system.timesAsked == 0, "only the user's click asks")
  }

  @Test func aSwapCountsAsAWholeOrNotAtAll() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.wish([office: ["escape": "grave", "grave": "escape", "f1": "f2"]])
    #expect(bench.counts(keyboard) == [Key.line("f1", "f2")])
    bench.system.allow(.allowed)
    bench.tables.lookAgain()
    bench.settle()
    #expect(bench.counts(keyboard).count == 3)
  }

  @Test func grantedLaterAndTakenBackAgain() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.wish([office: Self.both])
    bench.system.allow(.allowed)
    bench.tables.lookAgain()
    bench.settle()
    #expect(bench.counts(keyboard) == [free, letter])
    #expect(bench.trouble == nil)

    bench.system.allow(.refused)
    bench.tables.lookAgain()
    bench.settle()
    #expect(bench.counts(keyboard) == [free])
    #expect(bench.trouble == "1 key needs Input Monitoring")
  }

  /// An app that runs may hear of it only after a restart.
  @Test func anOldAnswerDoesNotCostTheFreeKeys() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    bench.system.allow(.allowed, really: false)
    bench.wish([office: Self.both])
    #expect(bench.counts(keyboard) == [free])

    // The table that can be read looks right, yet the next run hands it over.
    bench.system.allow(.allowed)
    let next = await KeyBench(bench.system, folder: bench.testFolder)
    next.wish([office: Self.both])
    #expect(bench.counts(keyboard) == [free, letter])
    let before = bench.system.tablesSet
    next.tables.look()
    #expect(bench.system.tablesSet == before, "once is enough")
  }

  /// Without the permission it could not be kept, so nothing of ours goes in.
  @Test func aLetterOfAnotherProgramIsNeverLost() async {
    let bench = await KeyBench()
    let keyboard = bench.system.plugIn(KeyBench.office)
    let other = Key.line("z", "y")
    bench.system.setTable([other], of: keyboard)
    bench.wish([office: ["caps_lock": "escape"]])
    #expect(bench.counts(keyboard) == [other] && bench.system.tablesSet == 0)
    #expect(bench.trouble == "Office: another program is in the way")
    bench.system.allow(.allowed)
    bench.tables.look()
    bench.settle()
    #expect(bench.counts(keyboard) == [other, free])
    #expect(bench.trouble == nil)
  }
}
