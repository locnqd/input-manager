import InputCore
import Testing

/// That Swift and the core mean the same. What a plan says, the core tests.
struct KeyTests {
  private let capsLock = KeyLine(from: 0x7_0000_0039, to: 0x7_0000_0029)

  @Test func everyKeyHasItsName() throws {
    #expect(Key.all.count > 100 && Key(named: "no_such_key") == nil)
    #expect(Key.all.allSatisfy { Key(named: $0.name) == $0 })
    #expect(Key.all == Key.all.sorted())
    #expect(try #require(Key(named: "a")).isRestricted)
    #expect(try !#require(Key(named: "left_command")).isRestricted)
  }

  @Test func aPlanComesBackWhole() throws {
    let change = try KeyChange(
      from: #require(Key(named: "caps_lock")), to: #require(Key(named: "escape")))
    let other = KeyLine(from: 0x7_0000_003a, to: 0)
    let own = OwnKeyLine(capsLock, pushedAside: 0)
    let before = [KeyLine(from: capsLock.from, to: 0), other]
    let plan = try KeyPlan(table: before, ours: [], changes: [change], mayRestricted: false)
    #expect(plan == .set([capsLock, other], ours: [own]))
    let again = try KeyPlan(
      table: [capsLock, other], ours: [own], changes: [change], mayRestricted: false)
    #expect(again == .keep(ours: [own]))
    let back = try KeyPlan(
      table: [capsLock, other], ours: [own], changes: [], mayRestricted: false)
    #expect(back == .set(before, ours: []))
    let guarded = try KeyPlan(
      table: [KeyLine(from: 0x7_0000_0004, to: 0)], ours: [], changes: [change],
      mayRestricted: false)
    #expect(guarded == .blocked)
  }

  @Test func whatIsLostIsNamed() throws {
    let away = try KeyChange(
      from: #require(Key(named: "escape")), to: #require(Key(named: "tab")))
    #expect(Key.lost(by: [away]).map(\.name) == ["escape"])
    #expect(Key.lost(by: []).isEmpty)
  }
}
