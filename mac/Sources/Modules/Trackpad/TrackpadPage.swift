import Actions
import InputCore
import ModuleKit
import SettingsStorage
import SwiftUI

struct TrackpadPage: View {
  @Binding var section: SettingsSection

  var body: some View {
    ForEach(TrackpadSettings.taps, id: \.name) { group in
      Section {
        Toggle(
          "Taps with \(group.fingers) fingers",
          isOn: settings.core[dynamicMember: group.path].enabled)
        if settings.wrappedValue.core[keyPath: group.path].enabled {
          ForEach(TrackpadSettings.tapCounts, id: \.1) { count, _, path in
            row(.tap(fingers: group.fingers, count: count), group.path.appending(path: path))
          }
        }
      }
    }
    ForEach(TrackpadSettings.swipes, id: \.name) { group in
      Section {
        Toggle(
          "Swipes with \(group.fingers) fingers",
          isOn: settings.core[dynamicMember: group.path].enabled)
        if settings.wrappedValue.core[keyPath: group.path].enabled {
          ForEach(TrackpadSettings.directions, id: \.1) { isUp, _, path in
            row(.swipe(fingers: group.fingers, isUp: isUp), group.path.appending(path: path))
          }
        }
      }
    }
    Section("What counts as a tap") {
      NumberRow(
        "Longest tap", help: "Fingers that rest longer are no tap.",
        number: settings.core.tap_at_most_ms, unit: "ms",
        range: InputCore.Settings.range(of: \.tap_at_most_ms), step: 10)
      NumberRow(
        "Movement", help: "How far fingers may slide, as part of the trackpad.",
        number: percent(\.tap_moves_less_than), unit: "%",
        range: movement, step: 0.5)
      NumberRow(
        "Time for the next tap",
        help:
          "A double tap must begin within this time. A single tap waits just as long, if a double tap is set.",
        number: settings.core.tap_window_ms, unit: "ms",
        range: InputCore.Settings.range(of: \.tap_window_ms), step: 10)
    }
    Section("Scrolling") {
      Toggle(isOn: settings.core.block_scroll_during_swipes) {
        Text("Hold back scrolling during swipes")
        Text("Keeps the page still while you swipe with 3 or 4 fingers.")
      }
    }
  }

  private var settings: Binding<TrackpadSettings> {
    Binding {
      TrackpadSettings(section)
    } set: {
      $0.write(to: &section)
    }
  }

  private func row(
    _ gesture: InputCore.Gesture, _ action: WritableKeyPath<InputCore.Settings, Action>
  ) -> some View {
    GestureRow(
      gesture, action: settings.core[dynamicMember: action],
      shortcut: settings.shortcuts[dynamicMember: \.[gesture]],
      caution: gesture == .swipe(fingers: 4, isUp: false)
        ? "Also acts when your fingers slide during a quick double tap." : nil)
  }

  /// The page shows parts of the trackpad in percent.
  private func percent(_ part: WritableKeyPath<InputCore.Settings, Float>) -> Binding<Double> {
    let part = settings.core[dynamicMember: part]
    return Binding {
      Self.percent(part.wrappedValue)
    } set: {
      part.wrappedValue = Float($0 / 100)
    }
  }

  private var movement: ClosedRange<Double> {
    let range = InputCore.Settings.range(of: \.tap_moves_less_than)
    return Self.percent(range.lowerBound)...Self.percent(range.upperBound)
  }

  /// With one digit after the point: 0.03 is 3, and not 2.9999999.
  private static func percent(_ part: Float) -> Double { (Double(part) * 1000).rounded() / 10 }
}
