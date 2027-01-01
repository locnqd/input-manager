import Host
import SettingsStorage
import Testing

@testable import Actions
@testable import InputManager

struct PanelContentTests {
  private let trackpad = HostStatus.Module(
    id: "trackpad", title: "Trackpad gestures", isOn: true, changesScrolling: true)
  private let mouse = HostStatus.Module(id: "mouse", title: "Reverse the mouse wheel", isOn: false)

  private func buttons(_ panel: PanelContent) -> [PanelCommand] {
    panel.notices.flatMap(\.buttons).map(\.command)
  }

  @Test func allIsWell() {
    let panel = PanelContent(isEnabled: true, hasPermission: true, modules: [trackpad, mouse])
    #expect(panel.notices.isEmpty)
    #expect(panel.modules.map(\.state) == ["Running", "Off"])
    #expect(panel.isActive)
  }

  @Test func aMissingPermissionIsNamedAsInSystemSettings() throws {
    let panel = PanelContent(isEnabled: true, hasPermission: false, modules: [trackpad])
    #expect(try #require(panel.notices.first).text.contains("“System & App Protection Override”"))
    #expect(buttons(panel) == [.openPrivacySettings])
    #expect(panel.modules.map(\.state) == ["Needs permission"])
    #expect(!panel.isActive)
  }

  @Test(arguments: ["No trackpad found", "Switched off after 3 faults"])
  func aModuleThatFailedSaysWhy(reason: String) {
    var module = trackpad
    module.problem = ModuleProblem(reason)
    let panel = PanelContent(isEnabled: true, hasPermission: true, modules: [module])
    #expect(panel.modules.map(\.state) == [reason])
    #expect(panel.modules.allSatisfy { $0.hasProblem && $0.isOn })
    #expect(!panel.isActive)

    module.isOn = false
    #expect(
      PanelContent(isEnabled: true, hasPermission: true, modules: [module]).modules.map(\.state)
        == ["Off"])
  }

  @Test func aModuleThatRunsWithTroubleSaysWhatIsMissing() {
    var module = trackpad
    module.trouble = ModuleProblem("1 key waits")
    let panel = PanelContent(isEnabled: true, hasPermission: true, modules: [module])
    #expect(panel.modules.map(\.state) == ["1 key waits"])
    #expect(panel.modules.allSatisfy(\.hasProblem) && panel.isActive)
    #expect(panel.modules.map(\.button?.command) == [.tryModuleAgain("trackpad")])

    // To start it again would change nothing.
    module.trouble = ModuleProblem("1 key waits", isSolvedOnPage: true)
    let other = PanelContent(isEnabled: true, hasPermission: true, modules: [module])
    #expect(other.modules.map(\.button?.command) == [.openPage("trackpad")])
  }

  /// Else nobody would know why the keys are still changed.
  @Test(arguments: [(false, true), (true, false)])
  func whatAModuleCouldNotUndoIsSaidThoughItIsOff(isOn: Bool, isEnabled: Bool) {
    var module = trackpad
    module.isOn = isOn
    module.trouble = ModuleProblem("Not all is undone")
    let panel = PanelContent(isEnabled: isEnabled, hasPermission: true, modules: [module])
    #expect(panel.modules.map(\.state) == ["Not all is undone"])
    #expect(panel.modules.allSatisfy { $0.hasProblem && $0.button == nil })
  }

  /// Nothing is open then.
  @Test func duringSleepNothingIsSaidToRun() {
    let panel = PanelContent(
      isEnabled: true, hasPermission: true, isAsleep: true, modules: [trackpad, mouse])
    #expect(panel.modules.map(\.state) == ["Paused while the Mac sleeps", "Off"])
    #expect(!panel.isActive)
  }

  @Test func scrollingThatIsLeftAloneIsExplained() {
    let panel = PanelContent(
      isEnabled: true, hasPermission: true, modules: [trackpad],
      scrollProblem: ModuleProblem("macOS stopped it"))
    #expect(panel.notices.map(\.text) == ["Scrolling is left as it is: macOS stopped it."])
    #expect(buttons(panel) == [.tryScrollingAgain])
    #expect(panel.modules.map(\.state) == ["Running, but cannot change scrolling"])
    #expect(panel.isActive, "the gestures go on")
  }

  /// To try again would lead nowhere then.
  @Test func withoutThePermissionOnlyThatIsExplained() {
    let problem = ModuleProblem("macOS no longer lets Input Manager change scrolling")
    let panel = PanelContent(
      isEnabled: true, hasPermission: false, modules: [trackpad], scrollProblem: problem)
    #expect(panel == PanelContent(isEnabled: true, hasPermission: false, modules: [trackpad]))
  }

  @Test func aSearchThatMayNotReadTheClipboardLeadsToTheWayOut() {
    let panel = PanelContent(
      isEnabled: true, hasPermission: true, searchProblem: .clipboardNotAllowed,
      modules: [trackpad])
    #expect(buttons(panel) == [.allowClipboard])
    #expect(panel.isActive, "everything else still works")
  }

  @Test func nothingIsActiveWhileItIsOff() {
    let panel = PanelContent(isEnabled: false, hasPermission: true, modules: [trackpad])
    #expect(!panel.isActive)
    #expect(panel.modules.map(\.state) == ["Off, because Input Manager is off"])
  }

  @Test(arguments: [
    SettingsKeeper.Trouble.newerFile, .cannotRead("Permission denied"),
    .cannotSave("No space left on device"),
  ])
  func aFileThatIsLeftAloneIsExplained(trouble: SettingsKeeper.Trouble) {
    let panel = PanelContent(
      isEnabled: true, hasPermission: true, modules: [trackpad],
      fileNotice: PanelContent.Notice(trouble))
    #expect(panel.notices.count == 1)
    #expect(buttons(panel) == [.saveAnyway, .showSettingsFile])
  }

  @Test func theUserIsToldOnceWhyASearchDidNothing() {
    var trouble = SearchTrouble()
    let ends: [SearchProblem?] = [
      .clipboardNotAllowed, .clipboardNotAllowed, .clipboardNotComplete, nil, .clipboardNotAllowed,
    ]
    var told: [Bool] = []
    for problem in ends {
      told.append(trouble.searchEnded(problem))
      #expect(trouble.problem == problem)
    }
    #expect(told == [true, false, true, false, false])
  }

  /// Otherwise it would cost energy for nothing.
  @Test @MainActor func macOSMaySlowTheAppDownWhileNothingRuns() {
    let alertness = Alertness()
    for isNeeded in [false, true, true, false] {
      alertness.isNeeded = isNeeded
      #expect(alertness.isNeeded == isNeeded)
    }
  }
}
