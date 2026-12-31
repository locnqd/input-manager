import Host
import Testing

@testable import Actions
@testable import InputManager

struct MenuContentTests {
  private let trackpad = HostStatus.Module(id: "trackpad", title: "Trackpad gestures", isOn: true)

  @Test func allIsWell() {
    let menu = MenuContent(isEnabled: true, hasPermission: true, modules: [trackpad])
    #expect(
      menu.lines == [
        .button("Enabled", isOn: true, .setEnabled(false)),
        .separator,
        .button("Trackpad gestures", isOn: true, .setModule("trackpad", isOn: false)),
        .separator,
        .button("Quit Input Manager", .quit),
      ])
    #expect(menu.isActive)
  }

  @Test func aMissingPermissionIsNamedAsInSystemSettings() {
    let menu = MenuContent(isEnabled: true, hasPermission: false, modules: [trackpad])
    #expect(menu.lines.contains(.text("“System & App Protection Override”.")))
    #expect(menu.lines.contains(.button("Open Privacy & Security…", .openPrivacySettings)))
    #expect(!menu.isActive)
  }

  @Test func aModuleThatFailedSaysWhyAndCanBeTriedAgainOrSwitchedOff() {
    var module = trackpad
    module.problem = ModuleProblem("Touch data is not usable")
    let menu = MenuContent(isEnabled: true, hasPermission: true, modules: [module])
    #expect(menu.lines.contains(.text("  Touch data is not usable")))
    #expect(menu.lines.contains(.button("  Try Again", .setModule("trackpad", isOn: true))))
    #expect(
      menu.lines.contains(
        .button("Trackpad gestures", isOn: true, .setModule("trackpad", isOn: false))))
    #expect(!menu.isActive)
  }

  @Test func scrollingThatIsLeftAloneIsExplained() {
    let menu = MenuContent(
      isEnabled: true, hasPermission: true, modules: [trackpad],
      scrollProblem: ModuleProblem("macOS stopped it"))
    #expect(menu.lines.contains(.text("macOS stopped it.")))
    #expect(menu.lines.contains(.text("Turn Enabled off and on to try again.")))
    #expect(menu.isActive, "the gestures go on")
  }

  /// The advice to turn Enabled off and on would be wrong then.
  @Test func withoutThePermissionOnlyThatIsExplained() {
    let problem = ModuleProblem("macOS no longer lets Input Manager change scrolling")
    let menu = MenuContent(
      isEnabled: true, hasPermission: false, modules: [trackpad], scrollProblem: problem)
    #expect(menu == MenuContent(isEnabled: true, hasPermission: false, modules: [trackpad]))
  }

  @Test func aSearchThatMayNotReadTheClipboardLeadsToTheWayOut() {
    let menu = MenuContent(
      isEnabled: true, hasPermission: true, searchProblem: .clipboardNotAllowed,
      modules: [trackpad])
    #expect(menu.lines.contains(.button("Allow Reading the Clipboard…", .allowClipboard)))
    // Everything else still works.
    #expect(menu.isActive)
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

  @Test func theIconIsPaleWhileDisabled() {
    #expect(!MenuContent(isEnabled: false, hasPermission: true, modules: [trackpad]).isActive)
  }
}
