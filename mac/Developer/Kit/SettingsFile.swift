import Foundation
import InputCore

/// Reads the settings that the tools take. What the file leaves out keeps its
/// default. The names are those of the Rust tool `list-actions`.
public enum SettingsFile {
  public static func read(_ data: Data) throws -> Settings {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let file = try decoder.decode(File.self, from: data)
    var settings = GestureCore.defaultSettings
    if let ms = file.tapWindowMs { settings.tap_window_ms = ms }
    if let ms = file.tapAtMostMs { settings.tap_at_most_ms = ms }
    if let distance = file.tapMovesLessThan { settings.tap_moves_less_than = distance }
    try set(&settings.three_finger_taps, to: file.threeFingerTaps)
    try set(&settings.four_finger_taps, to: file.fourFingerTaps)
    try set(&settings.five_finger_taps, to: file.fiveFingerTaps)
    try set(&settings.three_finger_swipes, to: file.threeFingerSwipes)
    try set(&settings.four_finger_swipes, to: file.fourFingerSwipes)
    return settings
  }

  private struct File: Decodable {
    var tapWindowMs: Double?
    var tapAtMostMs: Double?
    var tapMovesLessThan: Float?
    var threeFingerTaps: [String]?
    var fourFingerTaps: [String]?
    var fiveFingerTaps: [String]?
    var threeFingerSwipes: [String]?
    var fourFingerSwipes: [String]?
  }

  private static func set(_ group: inout TapGroup, to names: [String]?) throws {
    guard let names else { return }
    let actions = try names.map(action)
    guard actions.count == 3 else { throw Recording.Problem(description: "taps need 3 actions") }
    group = TapGroup(
      enabled: true, once: actions[0], twice: actions[1], three_times: actions[2])
  }

  private static func set(_ group: inout SwipeGroup, to names: [String]?) throws {
    guard let names else { return }
    let actions = try names.map(action)
    guard actions.count == 2 else { throw Recording.Problem(description: "swipes need 2 actions") }
    group = SwipeGroup(enabled: true, up: actions[0], down: actions[1])
  }

  private static func action(named name: String) throws -> Action {
    let known = (0...Int32.max).lazy.map { Action(rawValue: $0) }.prefix { $0.name != nil }
    guard let action = known.first(where: { $0.name == name }) else {
      throw Recording.Problem(description: "unknown action \(name)")
    }
    return action
  }
}
