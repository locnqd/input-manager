import Host
import Testing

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

  @Test func aModuleThatFailedSaysWhyAndCanBeTriedAgain() {
    var module = trackpad
    module.problem = ModuleProblem("Touch data is not usable")
    let menu = MenuContent(isEnabled: true, hasPermission: true, modules: [module])
    #expect(menu.lines.contains(.text("  Touch data is not usable")))
    #expect(
      menu.lines.contains(
        .button("Trackpad gestures", isOn: false, .setModule("trackpad", isOn: true))))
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

  @Test func theIconIsPaleWhileDisabled() {
    #expect(!MenuContent(isEnabled: false, hasPermission: true, modules: [trackpad]).isActive)
  }
}
