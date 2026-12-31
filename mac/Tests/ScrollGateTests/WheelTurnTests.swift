import CoreGraphics
import DeveloperKit
import Testing

@testable import ScrollGate

private let wholeFields: [CGEventField] = [
  .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
  .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2,
]
private let fractionFields: [CGEventField] = [
  .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
]

private func values(_ event: CGEvent) -> [Double] {
  wholeFields.map { Double(event.getIntegerValueField($0)) }
    + fractionFields.map(event.getDoubleValueField)
}

struct WheelTurnTests {
  @Test(arguments: [(3, 0), (-1, 0), (0, 2), (0, -5), (4, -7), (-2, -3)] as [(Int32, Int32)])
  func eachFieldIsTurnedOnce(up: Int32, aside: Int32) {
    let event = CGEvent.wheel(up: up, aside: aside)
    let before = values(event)
    #expect(before.contains { $0 != 0 })
    event.turnWheel()
    #expect(values(event) == before.map { -$0 })
    event.turnWheel()
    #expect(values(event) == before)
  }

  /// Wheels that turn fast send pixels that do not follow from the lines, so
  /// each field needs its own value.
  @Test func fieldsThatDoNotFollowFromEachOtherKeepTheirSize() {
    let event = CGEvent.wheel(up: 1, aside: 1)
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 37)
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -53)
    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 2.5)
    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -0.25)
    #expect(values(event) == [1, 1, 37, -53, 2.5, -0.25])
    event.turnWheel()
    #expect(values(event) == [-1, -1, -37, 53, -2.5, 0.25])
  }
}
