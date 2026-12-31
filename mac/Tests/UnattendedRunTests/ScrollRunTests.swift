import CoreGraphics
import DeveloperKit
import Foundation
import ScrollGate
import Synchronization
import Testing

@testable import unattended_run

/// The run about scrolling in real time. Only the tap is made up, so no
/// scrolling of the Mac is touched.
struct ScrollRunTests {
  /// The other end of a stream: a tap, and behind it the listener.
  private final class Way: Sendable {
    let scrolling = MadeUpTap.Player()
    let obstacle = Mutex<String?>(nil)
    let posted = Atomic<Int>(0)

    /// `reaches` says which events go through the tap. The others pass beside it.
    func stream(reaches: @escaping @Sendable (CGEvent) -> Bool = { _ in true }) -> ScrollStream {
      let itself = Mutex<ScrollStream?>(nil)
      let stream = ScrollStream(
        obstacle: { self.obstacle.withLock { $0 } },
        post: { event in
          self.posted.add(1, ordering: .relaxed)
          if !reaches(event) || self.scrolling.send(event) {
            itself.withLock { $0 }?.arrived(event)
          }
        })
      itself.withLock { $0 = stream }
      return stream
    }
  }

  @Test func theWholeRunPasses() async {
    let way = Way()
    let run = ScrollRun(
      stream: way.stream(), makeTap: { [way] in MadeUpTap(player: way.scrolling) })
    #expect(await run.problem() == nil)
    #expect(!way.scrolling.isOpen)
  }

  /// The run must be able to fail: here the gate has no hold on the events.
  @Test func aGateThatDoesNothingIsNoticed() async {
    let way = Way()
    let run = ScrollRun(
      stream: way.stream { _ in false }, makeTap: { [way] in MadeUpTap(player: way.scrolling) })
    let problem = await run.problem()
    run.end()
    #expect(problem?.hasPrefix("with the app, no touch, expected") == true)
  }

  /// Then the events at the end would show nothing.
  @Test func aHostThatHangsTooShortIsNoticed() async {
    let way = Way()
    let run = ScrollRun(
      stream: way.stream(), hangsForMs: 1000,
      makeTap: { [way] in MadeUpTap(player: way.scrolling) })
    let problem = await run.problem()
    run.end()
    #expect(problem == "the Host did not hang to the end")
  }

  @Test func theGuardStopsTheRunForGood() async {
    let way = Way()
    way.obstacle.withLock { $0 = "the screen is locked" }
    let stream = way.stream()
    let run = ScrollRun(stream: stream, makeTap: { [way] in MadeUpTap(player: way.scrolling) })
    #expect(await run.problem() == "the screen is locked")
    way.obstacle.withLock { $0 = nil }
    #expect(stream.send(.wheel(up: 1)) == nil)
    #expect(way.posted.load(ordering: .relaxed) == 0)
    #expect(!way.scrolling.isOpen, "the tap was never opened")
  }

  @Test func whatTheUserScrollsIsNotCounted() {
    let stream = Way().stream()
    let number = stream.send(.wheel(up: 1))
    stream.arrived(.wheel(up: -1))
    #expect(stream.sentCount == 1)
    #expect(stream.arrival(of: number)?.way == 1)
  }

  @Test func theFirstStepOfARealWheelIsLookedAt() {
    let stream = Way().stream()
    stream.send(.wheel(up: 1))
    stream.arrived(.trackpadScroll(up: 1))
    #expect(stream.realWheel == nil)

    let step = CGEvent.wheel(up: 1)
    step.setDoubleValueField(.scrollWheelEventRawDeltaAxis1, value: 1)
    stream.arrived(step)
    stream.arrived(.wheel(up: 1))
    #expect(stream.realWheel?.description == "raw filled, accelerated empty")
  }

  @Test func withoutTheTestWindowNothingIsSent() {
    let obstacle = TestWindow(file: URL(filePath: "/nowhere")).obstacleToScrolling()
    #expect(obstacle != nil)
  }
}
