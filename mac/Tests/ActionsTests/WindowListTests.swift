import CoreGraphics
import Testing

@testable import Actions

/// Which app gets the click if windows lie on top of each other.
struct WindowListTests {
  private let screen = CGRect(x: 0, y: 0, width: 1800, height: 1169)
  private let point = CGPoint(x: 700, y: 400)
  private let browser = ScreenWindow(
    owner: 1, layer: 0, opacity: 1, frame: CGRect(x: 0, y: 39, width: 1800, height: 1130))

  private func overlay(layer: Int = 24, opacity: Double = 1, part: CGRect? = nil) -> ScreenWindow {
    ScreenWindow(owner: 2, layer: layer, opacity: opacity, frame: part ?? screen)
  }

  private func owner(_ windows: ScreenWindow..., clicked: pid_t? = nil) -> pid_t? {
    WindowList.owner(at: point, of: windows, onScreen: screen) { clicked }
  }

  @Test func theNormalWindowOnTopCountsWithoutAskingFurther() {
    var asked = false
    let owner = WindowList.owner(at: point, of: [browser], onScreen: screen) {
      asked = true
      return nil
    }
    #expect(owner == 1)
    #expect(!asked)
  }

  @Test func anInvisibleWindowOverTheWholeScreenIsPassedOver() {
    #expect(owner(overlay(), browser, clicked: 1) == 1)
    #expect(owner(overlay(), overlay(layer: 101), browser, clicked: 1) == 1)
  }

  @Test func aTransparentWindowOverAPartOfTheScreenIsPassedOver() {
    let part = CGRect(x: 600, y: 300, width: 388, height: 394)
    #expect(owner(overlay(opacity: 0, part: part), browser, clicked: 1) == 1)
  }

  @Test func aWindowThatTakesTheClickIsNeverPassedOver() {
    #expect(owner(overlay(), browser, clicked: 2) == nil)
    #expect(owner(overlay(), browser, clicked: nil) == nil)
  }

  @Test func aWindowThatCanBeSeenIsNeverPassedOver() {
    // A small palette, whatever macOS answers.
    let part = CGRect(x: 600, y: 300, width: 388, height: 394)
    #expect(owner(overlay(part: part), browser, clicked: 1) == nil)
    // A normal window of another app, also under an invisible one.
    let other = ScreenWindow(owner: 3, layer: 0, opacity: 1, frame: screen)
    #expect(owner(other, browser, clicked: 1) == 3)
    #expect(owner(overlay(), other, browser, clicked: 1) == nil)
  }

  @Test func withoutANormalWindowNobodyCounts() {
    #expect(owner(overlay(), clicked: 2) == nil)
    let elsewhere = ScreenWindow(
      owner: 1, layer: 0, opacity: 1, frame: CGRect(x: 0, y: 500, width: 100, height: 100))
    #expect(owner(elsewhere) == nil)
  }
}
