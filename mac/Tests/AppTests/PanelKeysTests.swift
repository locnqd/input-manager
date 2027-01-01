import Testing

@testable import InputManager

/// With a made-up macOS: nothing comes to the front.
@MainActor struct PanelKeysTests {
  @Test func aClickMakesTheAppActiveAndThePanelKey() {
    let mac = FakeMac()
    mac.open(byClick: true)
    #expect(mac.timesAsked == 1)
    #expect(!mac.keys.reachThePanel, "macOS has not said yes yet")
    mac.isActive = true
    mac.keys.appBecameActive()
    #expect(mac.isPanelKey && mac.keys.reachThePanel)
  }

  /// A window can be key in an app that is not active, and gets no keys then.
  @Test func beingKeyAloneIsNotEnough() {
    let mac = FakeMac()
    mac.isPanelKey = true
    mac.open(byClick: true)
    #expect(!mac.keys.reachThePanel)
  }

  @Test func theKeysGoWhenTheUserGoesElsewhere() {
    let mac = FakeMac()
    mac.isActive = true
    mac.open(byClick: true)
    #expect(mac.keys.reachThePanel)
    mac.isActive = false
    mac.keys.lookAgain()
    #expect(!mac.keys.reachThePanel)
    mac.close()
    #expect(mac.timesGivenBack == 0)
  }

  @Test func theAppInFrontGetsTheKeysBack() {
    let mac = FakeMac()
    mac.isActive = true
    mac.open(byClick: true)
    mac.close()
    #expect(mac.timesGivenBack == 1 && !mac.keys.reachThePanel)
  }

  @Test func theSettingsWindowKeepsTheKeys() {
    let mac = FakeMac()
    mac.isActive = true
    mac.open(byClick: true)
    mac.keys.makeWayForWindow()
    mac.isPanelKey = false
    mac.keys.lookAgain()
    mac.keys.appBecameActive()
    #expect(!mac.isPanelKey, "the panel still fades")
    mac.close()
    #expect(mac.timesGivenBack == 0)
  }

  @Test func aPanelThatOpensByItselfAsksForNothing() {
    let mac = FakeMac()
    mac.open(byClick: false)
    #expect(mac.timesAsked == 0 && !mac.keys.reachThePanel)
  }
}

@MainActor private final class FakeMac {
  var isActive = false
  var isPanelKey = false
  private var isShown = false
  private(set) var timesAsked = 0
  private(set) var timesGivenBack = 0
  private(set) lazy var keys = PanelKeys(
    focus: .init(
      isActive: { [unowned self] in isActive },
      askToBeActive: { [unowned self] in timesAsked += 1 },
      appToGoBackTo: { [unowned self] in { self.timesGivenBack += 1 } },
      isPanelShown: { [unowned self] in isShown },
      isPanelKey: { [unowned self] in isPanelKey },
      makePanelKey: { [unowned self] in isPanelKey = true }))

  func open(byClick: Bool) {
    isShown = true
    keys.panelOpened(byClick: byClick)
  }

  func close() {
    isShown = false
    keys.panelClosed()
  }
}
