import CoreGraphics

extension CGEvent {
  /// Makes a scroll event go the other way, up and down as well as sideways.
  ///
  /// The way is written down ten times: for two axes, in lines, in pixels, in
  /// fractions of a line, and as the wheel sent it, before and after macOS
  /// made fast turns faster. macOS works out the pixels and fractions anew
  /// when the lines are written. So all are read before the first one is
  /// written, and the lines are written first.
  func turnWheel() {
    let linesDown = getIntegerValueField(.scrollWheelEventDeltaAxis1)
    let linesAside = getIntegerValueField(.scrollWheelEventDeltaAxis2)
    let pixelsDown = getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
    let pixelsAside = getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
    let fractionsDown = getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
    let fractionsAside = getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
    let rawDown = getDoubleValueField(.scrollWheelEventRawDeltaAxis1)
    let rawAside = getDoubleValueField(.scrollWheelEventRawDeltaAxis2)
    let fasterDown = getDoubleValueField(.scrollWheelEventAcceleratedDeltaAxis1)
    let fasterAside = getDoubleValueField(.scrollWheelEventAcceleratedDeltaAxis2)

    setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -linesDown)
    setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -linesAside)
    setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -pixelsDown)
    setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -pixelsAside)
    setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fractionsDown)
    setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -fractionsAside)
    setDoubleValueField(.scrollWheelEventRawDeltaAxis1, value: -rawDown)
    setDoubleValueField(.scrollWheelEventRawDeltaAxis2, value: -rawAside)
    setDoubleValueField(.scrollWheelEventAcceleratedDeltaAxis1, value: -fasterDown)
    setDoubleValueField(.scrollWheelEventAcceleratedDeltaAxis2, value: -fasterAside)
  }
}
