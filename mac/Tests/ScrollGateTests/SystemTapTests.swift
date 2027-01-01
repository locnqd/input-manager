import CoreGraphics
import Host
import Synchronization
import Testing

@testable import ScrollGate

/// The real tap with its thread, on a port that no event comes from. So these
/// need no permission and touch no scrolling.
struct SystemTapTests {
  private final class Mac: Sendable {
    /// Ports may be used from any thread, which Swift cannot know.
    private struct Port: @unchecked Sendable { let port: CFMachPort }
    private let port = Mutex<Port?>(nil)
    /// Each time the tap was switched on or off.
    let switched = Mutex<[Bool]>([])
    let news = Mutex<[String]>([])

    var calls: SystemTapCalls {
      SystemTapCalls(
        isAllowed: { true },
        make: { _ in
          let port = CFMachPortCreate(nil, { _, _, _, _ in }, nil, nil)!
          self.port.withLock { [port = Port(port: port)] in $0 = port }
          return port
        },
        enable: { _, isOn in self.switched.withLock { $0.append(isOn) } },
        isEnabled: { _ in true })
    }

    func killPort() {
      port.withLock { if let port = $0?.port { CFMachPortInvalidate(port) } }
    }

    func openGate() throws -> ScrollGate {
      let gate = ScrollGate(makeTap: { SystemTap(calls: self.calls, looksEveryS: 0.02) })
      try gate.open { news in
        guard case .gaveUp(let problem) = news else { return }
        self.news.withLock { $0.append(problem.message) }
      }
      return gate
    }
  }

  /// macOS may report that like a tap that was too slow.
  @Test func openingNeverSwitchesItOff() throws {
    let mac = Mac()
    let gate = try mac.openGate()
    #expect(mac.switched.withLock { $0 } == [])
    gate.close()
    #expect(mac.switched.withLock { $0 } == [false])
  }

  @Test func aPortThatDiesIsReportedOnce() async throws {
    let mac = Mac()
    let gate = try mac.openGate()
    mac.killPort()
    for _ in 1...500 where mac.news.withLock({ $0.isEmpty }) {
      try await Task.sleep(for: .milliseconds(10))
    }
    try await Task.sleep(for: .milliseconds(100))
    #expect(mac.news.withLock { $0 } == ["macOS stopped it from changing scrolling"])
    gate.close()
  }

  @Test func closingIsNoNews() async throws {
    let mac = Mac()
    try mac.openGate().close()
    try await Task.sleep(for: .milliseconds(200))
    #expect(mac.news.withLock { $0 } == [])
  }

  @Test func aTapThatMacOSRefusesIsAProblem() {
    var calls = Mac().calls
    calls.make = { _ in nil }
    let gate = ScrollGate(makeTap: { [calls] in SystemTap(calls: calls) })
    #expect(throws: ModuleProblem.self) { try gate.open { _ in } }
  }
}
