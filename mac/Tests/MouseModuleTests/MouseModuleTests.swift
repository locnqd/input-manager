import Host
import Synchronization
import Testing

@testable import MouseModule

/// Natural scrolling, switched by the test.
private final class MadeUpDirection: ScrollDirection {
  private(set) var tell: (@Sendable (Bool) -> Void)?
  func watch(_ tell: @escaping @Sendable (Bool) -> Void) { self.tell = tell }
  func stop() { tell = nil }
}

struct MouseModuleTests {
  @Test func theWheelIsTurnedOnlyWhileNaturalScrollingIsOn() throws {
    let direction = MadeUpDirection()
    let module = MouseModule(direction: direction)
    let said = Said()
    try module.start(sending: said.add)
    direction.tell?(true)
    direction.tell?(false)
    direction.tell?(true)
    #expect(said.needs == [.turnedWheel, [], .turnedWheel])
  }

  @Test func offMeansThatItDoesNotLook() throws {
    let direction = MadeUpDirection()
    let module = MouseModule(direction: direction)
    #expect(direction.tell == nil)
    try module.start { _ in }
    #expect(direction.tell != nil)
    module.stop()
    #expect(direction.tell == nil)
  }

  @Test func theSettingOfMacOS() {
    #expect(SystemScrollDirection.isNatural(true))
    #expect(!SystemScrollDirection.isNatural(false))
    #expect(!SystemScrollDirection.isNatural(0))
    #expect(SystemScrollDirection.isNatural(nil), "nobody ever changed it")
  }
}

private final class Said: Sendable {
  private let all = Mutex<[ScrollNeeds]>([])
  var needs: [ScrollNeeds] { all.withLock { $0 } }
  func add(_ event: ModuleEvent) {
    if case .scrolling(let needs) = event { all.withLock { $0.append(needs) } }
  }
}
