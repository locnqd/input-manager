import CInputCore
import Testing

@testable import InputCore

/// The core has its own tests, in `core/tests`. These here only show that Swift
/// and Rust understand each other.
struct GestureCoreTests {
  @Test func aTapWithFourFingersPastes() throws {
    var settings = GestureCore.defaultSettings
    settings.four_finger_taps.once = .paste
    let core = try GestureCore(settings: settings)

    // Four fingers rest for 64 ms, lift within 16 ms, and nothing follows.
    var commands: [Command] = []
    for (atMs, fingers) in [(1000.0, 4), (1032, 4), (1064, 3), (1072, 1), (1080, 0)] {
      commands += try core.touch(
        atMs: atMs, device: 1, fingers: Int32(fingers), points: points(fingers))
    }
    #expect(commands.contains(.wake(afterMs: 350)))
    #expect(!commands.contains(.run(.paste, .tap(fingers: 4, count: 1))))

    let later = try core.wake(atMs: 1080 + 350)
    #expect(later.first == .run(.paste, .tap(fingers: 4, count: 1)))
    #expect(Action.paste.name == "paste")
  }

  @Test func aSwipeUpBlocksScrollingAndRunsItsAction() throws {
    let core = try GestureCore()
    var commands: [Command] = []
    for step in 0...10 {
      commands += try core.touch(
        atMs: 1000 + Double(step) * 8, device: 1, fingers: 3,
        points: points(3, up: Float(step) * 0.02))
    }
    #expect(commands.contains(.blockScroll(.everything, atMostMs: 1000)))
    let action = Command.run(.missionControl, .swipe(fingers: 3, isUp: true))
    #expect(!commands.contains(action))

    // It acts when the first finger lifts.
    #expect(
      try core.touch(atMs: 1088, device: 1, fingers: 2, points: points(2, up: 0.2))
        .contains(action))
    #expect(!(try core.touch(atMs: 1096, device: 1, fingers: 0, points: []).contains(action)))
  }

  @Test func dataThatCannotBeTrueIsReported() throws {
    let core = try GestureCore()
    var commands: [Command] = []
    for step in 0..<3 {
      commands += try core.touch(
        atMs: 1000 + Double(step) * 8, device: 1, fingers: 1,
        points: [Point(x: .nan, y: 0.5)])
    }
    #expect(commands == [.touchDataUnusable])
  }

  @Test func anUnknownActionIsRefused() {
    var settings = GestureCore.defaultSettings
    settings.three_finger_taps.once = Action(rawValue: 99)
    #expect(throws: GestureCore.Failure.unknownAction) {
      try GestureCore(settings: settings)
    }
  }

  private func points(_ count: Int, up: Float = 0) -> [Point] {
    (0..<count).map { Point(x: 0.3 + Float($0) * 0.1, y: 0.4 + up) }
  }
}

/// The gate is only opened if this says so, and only the core knows better.
struct HoldingBackScrollingTests {
  @Test(arguments: [true, false], [(false, false), (true, false), (false, true)])
  func isForeseenExactlyWhenTheCoreAsksForIt(
    switchIsOn: Bool, swipes: (three: Bool, four: Bool)
  ) throws {
    var settings = GestureCore.defaultSettings
    settings.block_scroll_during_swipes = switchIsOn
    settings.three_finger_swipes = SwipeGroup(enabled: swipes.three, up: .copy, down: .none)
    settings.four_finger_swipes = SwipeGroup(
      enabled: true, up: .none, down: swipes.four ? .paste : .none)
    let core = try GestureCore(settings: settings)
    let points = (0..<4).map { Point(x: 0.3 + Float($0) * 0.1, y: 0.4) }
    let commands = try core.touch(atMs: 1000, device: 1, fingers: 4, points: points)
    let asks = commands.contains { if case .blockScroll = $0 { true } else { false } }
    #expect(asks == settings.mayHoldBackScrolling)
  }
}

struct LimitTests {
  @Test func theCoreSaysHowFarNumbersGo() {
    #expect(Settings.range(of: \.tap_window_ms) == 150...1000)
    #expect(Settings.range(of: \.tap_at_most_ms) == 50...1000)
    #expect(Settings.range(of: \.tap_moves_less_than) == 0.005...0.5)
  }

  @Test func onlyWhatIsBeyondThemChanges() {
    var settings = GestureCore.defaultSettings
    settings.tap_window_ms = 5
    settings.swipe_distance = .nan
    settings.three_finger_taps.once = .undo
    let limited = settings.limited
    #expect(limited.tap_window_ms == 150)
    #expect(limited.swipe_distance == GestureCore.defaultSettings.swipe_distance)
    #expect(limited.tap_at_most_ms == settings.tap_at_most_ms)
    #expect(limited.three_finger_taps.once == .undo)
  }
}
