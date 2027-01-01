import Synchronization

/// What was sent to the Host and not taken yet, in the order in which it came.
///
/// Calling the Host wakes its thread, which costs far more than all the work on
/// one touch report. While the same fingers only move, nothing can happen: a tap
/// or a swipe ends when a finger lifts. So those reports wait here for the next
/// one that matters, and the Host then takes all of them, each with its own time.
final class Inbox: Sendable {
  struct Letter: Sendable {
    var content: Content
    var arrivedAtMs: Double
  }

  enum Content: Sendable {
    /// With the module it is from, and which run of it.
    case event(ModuleEvent, sender: Int, run: Int)
    case settings(HostSettings)
    case openAllAnew
  }

  /// About 80 ms, and 200 ms for one finger, which only moves the pointer. Both are
  /// far below the second after which a trackpad counts as silent.
  static func mostWaiting(fingers: Int32) -> Int { fingers == 1 ? 25 : 10 }

  private struct Fingers: Equatable {
    var sender: Int
    /// A module that was started anew does not know what lay there before.
    var run: Int
    var device: UInt64
    var count: Int32
  }

  private struct Contents {
    var letters: [Letter] = []
    var latest: Fingers?
    var isHostCalled = false
  }

  private let contents = Mutex(Contents())

  /// Whether the Host has to be called now. May be used from any thread.
  func put(_ letter: Letter) -> Bool {
    contents.withLock { contents in
      contents.letters.append(letter)
      var fingers: Fingers?
      if case .event(.touch(let report), let sender, let run) = letter.content {
        fingers = Fingers(
          sender: sender, run: run, device: report.device, count: report.fingers)
      }
      let isAsBefore = fingers == contents.latest
      contents.latest = fingers
      if contents.isHostCalled { return false }
      if let fingers, isAsBefore,
        contents.letters.count < Self.mostWaiting(fingers: fingers.count)
      {
        return false
      }
      contents.isHostCalled = true
      return true
    }
  }

  /// The next report calls the Host, whatever it is. If one waits already, no
  /// other may follow: then the Host has to be called now.
  func callAtTheNext() -> Bool {
    contents.withLock { contents in
      contents.latest = nil
      if contents.letters.isEmpty || contents.isHostCalled { return false }
      contents.isHostCalled = true
      return true
    }
  }

  func takeAll() -> [Letter] {
    contents.withLock { contents in
      contents.isHostCalled = false
      let letters = contents.letters
      contents.letters = []
      contents.letters.reserveCapacity(Self.mostWaiting(fingers: 1))
      return letters
    }
  }
}
