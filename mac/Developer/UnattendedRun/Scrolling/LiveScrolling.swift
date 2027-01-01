import ApplicationServices
import CoreGraphics
import DeveloperKit
import Foundation
import ScrollGate

/// The two runs about scrolling. Each returns what went wrong, or nil.
enum LiveScrolling {
  private static let post: @Sendable (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }

  /// Shows that nothing is sent while the test window is not in front. Even if
  /// the guard failed, only an event that scrolls by nothing would go out.
  static func testGuard() -> String? {
    guard TestWindow.running == nil else { return "TextEdit is running" }
    let window = TestWindow(file: URL(filePath: "/nowhere"))
    let stream = ScrollStream(obstacle: window.obstacleToScrolling, post: post)
    for _ in 1...3 { stream.send(.wheel(up: 0)) }
    print("held back because: \(stream.stoppedBecause ?? "nothing")")
    print("events let through: \(stream.sentCount)")
    return stream.sentCount == 0 ? nil : "the guard let an event through"
  }

  /// Scrolls for real, in the test window only.
  static func live(_ ending: Ending) async throws -> String? {
    guard AXIsProcessTrusted() else { return "the permission is missing" }
    guard let window = try await TestWindow.open() else {
      return "TextEdit is running, and may hold somebody's document"
    }
    ending.add(window.close)
    try await Task.sleep(for: .seconds(3))
    if let obstacle = window.obstacle() { return obstacle }
    guard window.text == "" else { return "the test window is not empty" }

    // Scrolling goes to the window under the pointer.
    guard let middle = window.middle, let pointer = CGEvent(source: nil)?.location else {
      return "the place of the test window is unknown"
    }
    ending.add { CGWarpMouseCursorPosition(pointer) }
    CGWarpMouseCursorPosition(middle)
    try await Task.sleep(for: .milliseconds(300))

    let stream = ScrollStream(obstacle: window.obstacleToScrolling, post: post)
    guard let listener = ScrollListener(telling: stream) else {
      return "macOS does not let it hear scroll events"
    }
    ending.add(listener.stop)

    let run = ScrollRun(stream: stream, makeTap: { SystemTap() })
    ending.add(run.end)
    let problem = await run.problem()
    let wheel = stream.realWheel?.description ?? "nobody turned one"
    print("the newer fields of a real wheel: \(wheel)")
    if let problem { return problem }
    return forcedStop(stream)
  }

  private static func forcedStop(_ stream: ScrollStream) -> String? {
    guard let child = HoldingChild() else { return "the second program cannot hold back scrolling" }
    let held = ScrollLook(through: stream)
    child.kill()
    let freed = ScrollLook(through: stream)
    if let reason = stream.stoppedBecause { return reason }
    print("a second program holds it: \(held)")
    print("right after it was killed: \(freed)")
    guard held == ScrollLook(fingers: .held, rollingOn: .held, wheel: .arrives) else {
      return "the second program held back nothing"
    }
    guard child.wouldStillHold else { return "it took too long to show anything" }
    return freed == .free ? nil : "scrolling is not free after a forced stop"
  }
}
