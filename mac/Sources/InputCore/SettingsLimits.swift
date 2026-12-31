import CInputCore

extension Settings {
  /// The same settings with each number brought to the nearest one that makes
  /// sense. The core has the limits, so that they stand in one place.
  public var limited: Settings {
    var settings = self
    let status = input_core_limit_settings(&settings)
    // Every `Action` that the app can make is known to the core.
    assert(status == INPUT_CORE_OK)
    return settings
  }

  /// How far a number can go, such as 150...1000 for `tap_window_ms`.
  public static func range<Number: BinaryFloatingPoint>(
    of number: WritableKeyPath<Settings, Number>
  ) -> ClosedRange<Number> {
    func furthest(_ value: Number) -> Number {
      var settings = GestureCore.defaultSettings
      settings[keyPath: number] = value
      return settings.limited[keyPath: number]
    }
    return furthest(-.infinity)...furthest(.infinity)
  }
}
