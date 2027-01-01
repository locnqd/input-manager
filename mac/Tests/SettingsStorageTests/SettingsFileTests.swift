import Foundation
import Testing

@testable import SettingsStorage

/// Each test has a folder of its own, which goes away with it.
final class SettingsFileTests {
  private let folder = FileManager.default.temporaryDirectory
    .appending(path: "input-manager-test-\(UUID().uuidString)")
  private lazy var file = SettingsFile(folder: folder)

  deinit {
    chmod(folder.path, 0o700)
    try? FileManager.default.removeItem(at: folder)
  }

  private func put(_ text: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file.url)
  }
  private var text: String? { try? String(contentsOf: file.url, encoding: .utf8) }
  private var names: [String] {
    (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.sorted() ?? []
  }
  private func mode(_ url: URL) throws -> Int {
    try #require(
      FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
  }
  private func keeper(first: () -> SettingsSection = { SettingsSection() }) -> SettingsKeeper {
    SettingsKeeper(file: file, defaults: section("default", 1), first: first)
  }
  private func section(_ name: String, _ value: Double) -> SettingsSection {
    var section = SettingsSection()
    section.set(name, to: value)
    return section
  }

  // MARK: What can be read

  @Test func theFirstStartMakesAFileThatOnlyTheUserCanRead() throws {
    let keeper = keeper { section("a", 0.03) }
    #expect(keeper.start == .first)
    #expect(keeper.trouble == nil)
    #expect(text == "{\n  \"a\" : 0.03,\n  \"version\" : 1\n}\n")
    #expect(try mode(file.url) == 0o600)
    #expect(try mode(folder) == 0o700)
    #expect(names == ["settings.json"])
    #expect(
      self.keeper {
        Issue.record("not the first start")
        return .init()
      }.start == .usual)
  }

  @Test(arguments: [
    "", "{", #"{"version": 1, "app": {"enab"#, "[1]", "12", "nonsense",
    #"{"version": "one"}"#, String(repeating: "[", count: 10_000),
  ])
  func aBrokenFileIsKeptAsideAndTheDefaultsCount(broken: String) throws {
    try put(broken)
    var keeper = keeper {
      Issue.record("not the first start")
      return .init()
    }
    guard case .afterBrokenFile(let name) = keeper.start else {
      Issue.record("not seen as broken")
      return
    }
    #expect(keeper.settings == section("default", 1))
    #expect(keeper.trouble == nil)
    #expect(names == [name, "settings.json"].sorted())
    #expect(try String(contentsOf: folder.appending(path: name), encoding: .utf8) == broken)
    keeper.change(to: section("a", 1))
    #expect(file.read() != .broken)
  }

  @Test func aFileThatIsFarTooLargeIsBroken() throws {
    try put("{\"a\": \"" + String(repeating: "x", count: SettingsFile.mostBytes) + "\"}")
    #expect(file.read() == .broken)
  }

  @Test func filesKeptInTheSameSecondDoNotReplaceEachOther() throws {
    let now = Date(timeIntervalSince1970: 0)
    var kept: [String] = []
    for text in ["one", "two", "three"] {
      try put(text)
      kept.append(try file.keepAside(now: now))
    }
    #expect(Set(kept).count == 3)
    #expect(names == kept.sorted())
    #expect(kept[0].wholeMatch(of: /settings 19\d\d-\d\d-\d\d \d\d\.\d\d\.\d\d\.json/) != nil)
  }

  @Test func aNewerFileStaysUntilTheUserSaysSo() throws {
    let newer = #"{"version": 2, "a": 5}"#
    try put(newer)
    var keeper = keeper()
    #expect(keeper.trouble == .newerFile)
    #expect(keeper.settings == section("default", 1))
    keeper.change(to: section("a", 1))
    #expect(keeper.settings == section("a", 1), "the change counts")
    #expect(text == newer)

    keeper.saveAnyway()
    #expect(keeper.trouble == nil)
    #expect(self.keeper().settings.number("a") == 1)
    let kept = try #require(names.first { $0 != "settings.json" })
    #expect(try String(contentsOf: folder.appending(path: kept), encoding: .utf8) == newer)
  }

  @Test func aFileWithoutAVersionCounts() throws {
    try put(#"{"a": 5}"#)
    #expect(keeper().settings.number("a") == 5)
  }

  @Test func aFileThatCannotBeReadIsLeftAlone() throws {
    try put(#"{"a": 5}"#)
    chmod(file.url.path, 0)
    var keeper = keeper()
    #expect(keeper.trouble == .cannotRead("Permission denied"))
    keeper.change(to: section("a", 1))
    chmod(file.url.path, 0o600)
    #expect(text == #"{"a": 5}"#)
  }

  // MARK: Saving

  /// Another file could take its place, but whoever made it so wants to keep it.
  @Test func aReadOnlyFileStaysAndChangesCountAnyway() throws {
    try put(#"{"a": 5}"#)
    chmod(file.url.path, 0o400)
    var keeper = keeper()
    #expect(keeper.trouble == nil)
    for _ in 1...2 {
      keeper.change(to: section("a", 1))
      #expect(keeper.trouble == .cannotSave("“settings.json” is read-only or locked"))
      #expect(keeper.settings.number("a") == 1)
      keeper.saveAnyway()
    }
    #expect(text == #"{"a": 5}"#)
    #expect(names == ["settings.json"])
    #expect(try mode(file.url) == 0o400)

    chmod(file.url.path, 0o600)
    keeper.saveAnyway()
    #expect(keeper.trouble == nil)
    #expect(self.keeper().settings.number("a") == 1)
  }

  /// Locked before the app looks, or so late that only the last step fails. That
  /// stands for every other reason.
  @Test(arguments: [false, true])
  func aSaveThatFailsAgainAndAgainLeavesNoCopies(isLate: Bool) throws {
    let old = #"{"a": "bad"}"#
    try put(old)
    let path = file.url.path
    defer { chflags(path, 0) }
    if isLate { file.makeSure = { _ in chflags(path, UInt32(UF_IMMUTABLE)) == 0 } }
    var keeper = keeper()
    let unusable = { (section: SettingsSection) in section.text("a") == nil ? [] : ["a"] }
    for value in 1...3 {
      chflags(path, isLate ? 0 : UInt32(UF_IMMUTABLE))
      keeper.change(unusable: unusable) { $0.set("a", to: Double(value)) }
      let reason =
        isLate ? "Operation not permitted" : "“settings.json” is read-only or locked"
      #expect(keeper.trouble == .cannotSave(reason))
      #expect(names == ["settings.json"])
    }
    #expect(text == old)
    if isLate { return }

    chflags(path, 0)
    keeper.saveAnyway()
    #expect(keeper.trouble == nil)
    let kept = try #require(names.first { $0 != "settings.json" })
    #expect(try String(contentsOf: folder.appending(path: kept), encoding: .utf8) == old)
    #expect(names.count == 2)
  }

  /// Another program took the file away, or made it unreadable, just before.
  @Test(arguments: [false, true])
  func aCopyThatFailsLeavesAnEarlierOne(isThere: Bool) throws {
    try put("new")
    if isThere { chmod(file.url.path, 0) } else { unlink(file.url.path) }
    let earlier = folder.appending(path: "settings 2027-01-31 18.05.09.json")
    try Data("old".utf8).write(to: earlier)
    #expect(!file.copy(file.url.path, to: earlier.path))
    #expect(try String(contentsOf: earlier, encoding: .utf8) == "old")
  }

  /// The new contents reach the disk, but the copy of the old ones does not.
  @Test func anOldFileStaysUntilTheDiskHoldsItsCopy() throws {
    let old = #"{"a": "bad"}"#
    try put(old)
    let folder = folder
    file.makeSure = { file in
      var (written, kept) = (stat(), stat())
      fstat(file, &written)
      let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
      let copy = names.first { $0.hasPrefix("settings ") }
      guard let copy, stat(folder.appending(path: copy).path, &kept) == 0,
        kept.st_ino == written.st_ino
      else { return true }
      errno = EIO
      return false
    }
    var keeper = keeper()
    let unusable = { (_: SettingsSection) in ["a"] }
    keeper.change(unusable: unusable) { $0.set("a", to: 1.0) }
    #expect(keeper.trouble == .cannotSave("Input/output error"))
    #expect(names == ["settings.json"])
    #expect(text == old)
  }

  @Test func aRuleAgainstDeletingLeavesNoCopies() throws {
    try put(#"{"a": "bad"}"#)
    let rule = "!#acl 1\ngroup:ABCDEFAB-CDEF-ABCD-EFAB-CDEF0000000C:everyone:12:deny:delete\n"
    let rules = try #require(acl_from_text(rule))
    let none = try #require(acl_init(0))
    defer {
      for name in names { acl_set_file(folder.appending(path: name).path, ACL_TYPE_EXTENDED, none) }
      acl_free(UnsafeMutableRawPointer(rules))
      acl_free(UnsafeMutableRawPointer(none))
    }
    try #require(acl_set_file(file.url.path, ACL_TYPE_EXTENDED, rules) == 0)
    var keeper = keeper()
    let unusable = { (_: SettingsSection) in ["a"] }
    for value in 1...3 {
      keeper.change(unusable: unusable) { $0.set("a", to: Double(value)) }
      #expect(keeper.trouble == .cannotSave("Permission denied"))
      #expect(names == ["settings.json"])
    }
  }

  @Test func aReadOnlyFileThatIsDamagedStaysToo() throws {
    try put("{")
    chmod(file.url.path, 0o400)
    var keeper = keeper()
    let reason = "It is damaged and cannot be put aside: “settings.json” is read-only or locked"
    #expect(keeper.trouble == .cannotRead(reason))
    keeper.look()
    #expect(keeper.trouble == .cannotRead(reason), "nobody changed it since")
    keeper.change(to: section("a", 1))
    #expect(text == "{" && names == ["settings.json"])
  }

  @Test func beforeSomethingUnusableIsWrittenOverTheFileIsCopied() throws {
    let old = #"{"a": "good", "b": {"c": "bad"}}"#
    try put(old)
    var keeper = keeper()
    let unusable = { (section: SettingsSection) in
      section[section: "b"].text("c") == nil ? [] : ["b.c"]
    }
    // Something else changes, so nothing is lost.
    keeper.change(unusable: unusable) { $0.set("a", to: 1) }
    #expect(names == ["settings.json"])
    let before = text

    // It has to outlast a save that fails.
    chmod(folder.path, 0o500)
    keeper.change(unusable: unusable) { $0[section: "b"].set("c", to: 2) }
    #expect(keeper.trouble == .cannotSave("Permission denied"))
    chmod(folder.path, 0o700)
    keeper.saveAnyway()
    #expect(keeper.trouble == nil)
    let kept = try #require(names.first { $0 != "settings.json" })
    #expect(try String(contentsOf: folder.appending(path: kept), encoding: .utf8) == before)
    #expect(self.keeper().settings[section: "b"].number("c") == 2)

    keeper.change(unusable: unusable) { $0[section: "b"].set("c", to: 3) }
    #expect(names.count == 2, "once is enough")
  }

  @Test func withoutTheFileThereIsNothingToCopy() throws {
    try put(#"{"a": "bad"}"#)
    var keeper = keeper()
    try FileManager.default.removeItem(at: file.url)
    let unusable = { (_: SettingsSection) in ["a"] }
    keeper.change(unusable: unusable) { $0.set("a", to: 1) }
    #expect(keeper.trouble == nil && names == ["settings.json"])
  }

  @Test func aFolderThatCannotBeWrittenIsNamedAndChangesCountAnyway() throws {
    try put(#"{"a": 5}"#)
    chmod(folder.path, 0o500)
    var keeper = keeper()
    keeper.change(to: section("a", 1))
    #expect(keeper.trouble == .cannotSave("Permission denied"))
    #expect(keeper.settings.number("a") == 1)
    #expect(text == #"{"a": 5}"#)

    chmod(folder.path, 0o700)
    keeper.saveAnyway()
    #expect(keeper.trouble == nil)
    #expect(self.keeper().settings.number("a") == 1)
  }

  /// The new contents fit only in part.
  @Test func aFullDiskLeavesTheOldFileWhole() throws {
    try put(#"{"a": 5}"#)
    file.write = { file, bytes in
      guard lseek(file, 0, SEEK_CUR) == 0 else {
        errno = ENOSPC
        return -1
      }
      return Darwin.write(file, bytes.baseAddress, 10)
    }
    var keeper = keeper()
    keeper.change(to: section("a", 1))
    #expect(keeper.trouble == .cannotSave("No space left on device"))
    #expect(text == #"{"a": 5}"#)
    #expect(names == ["settings.json"], "nothing half is left")
  }

  @Test func aDiskThatTakesABiteAtATimeGetsAll() throws {
    file.write = { Darwin.write($0, $1.baseAddress, min($1.count, 3)) }
    #expect(keeper { section("a", 5) }.trouble == nil)
    #expect(self.keeper().settings.number("a") == 5)
  }

  @Test func whatACrashLeftBehindIsNoHindrance() throws {
    try put(#"{"a": 5}"#)
    try Data("half".utf8).write(to: folder.appending(path: ".settings.json.unfinished-99999999"))
    var keeper = keeper()
    keeper.change(to: section("a", 1))
    #expect(names == ["settings.json"])
    #expect(self.keeper().settings.number("a") == 1)
  }

  @Test func twoQuickChangesAreBothSaved() throws {
    var keeper = keeper()
    var settings = keeper.settings
    settings.set("a", to: 1)
    keeper.change(to: settings)
    settings.set("b", to: true)
    keeper.change(to: settings)
    let saved = self.keeper().settings
    #expect(saved.number("a") == 1)
    #expect(saved.flag("b") == true)
  }

  /// Without anybody having asked the keeper to look.
  @Test func aChangeKeepsWhatSomebodyElseWroteMeanwhile() throws {
    var keeper = keeper { section("ours", 1) }
    try put(#"{"version": 1, "ours": 1, "theirs": 5}"#)
    keeper.change { $0.set("ours", to: 2) }
    #expect(text == "{\n  \"ours\" : 2,\n  \"theirs\" : 5,\n  \"version\" : 1\n}\n")
    #expect(keeper.trouble == nil)
  }

  @Test func aLinkToTheFileStaysALink() throws {
    try put("{}")
    let elsewhere = folder.appending(path: "elsewhere.json")
    try FileManager.default.moveItem(at: file.url, to: elsewhere)
    try FileManager.default.createSymbolicLink(at: file.url, withDestinationURL: elsewhere)
    try file.replace(with: section("a", 1))
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.url.path) != "")
    #expect(try String(contentsOf: elsewhere, encoding: .utf8).contains("\"a\" : 1"))
  }

  @Test func aLinkThatLeadsNowhereIsNoFirstStart() throws {
    try put("{}")
    try FileManager.default.removeItem(at: file.url)
    let away = folder.appending(path: "away.json").path
    try FileManager.default.createSymbolicLink(atPath: file.url.path, withDestinationPath: away)
    var keeper = keeper {
      Issue.record("not the first start")
      return .init()
    }
    #expect(keeper.trouble == .cannotRead("The link “settings.json” leads nowhere"))
    keeper.change(to: section("a", 1))
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: file.url.path) == away)
    #expect(names == ["settings.json"])

    keeper.saveAnyway()
    #expect(keeper.trouble == nil)
    #expect(names.count == 2, "the link has a dated name")
    #expect(self.keeper().settings.number("a") == 1)
  }

  @Test func aLinkToADamagedFileStaysAndTheFileIsKept() throws {
    let other = folder.appending(path: "other")
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    try Data("half".utf8).write(to: other.appending(path: "mine.json"))
    try FileManager.default.createSymbolicLink(
      atPath: file.url.path, withDestinationPath: "other/mine.json")
    guard case .afterBrokenFile(let name) = keeper().start else {
      Issue.record("not seen as broken")
      return
    }
    #expect(
      try FileManager.default.destinationOfSymbolicLink(atPath: file.url.path) == "other/mine.json")
    #expect(try String(contentsOf: other.appending(path: name), encoding: .utf8) == "half")
    #expect(keeper().settings.number("default") == 1)
  }

  @Test(arguments: [true, false])
  func whatIsNoFileIsLeftAlone(isFolder: Bool) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if isFolder {
      try FileManager.default.createDirectory(at: file.url, withIntermediateDirectories: false)
    } else {
      #expect(mkfifo(file.url.path, 0o600) == 0)
    }
    #expect(keeper().trouble == .cannotRead("“settings.json” is no file"))
    #expect(names == ["settings.json"])
  }

  @Test func aFileThatAnotherAppIsWritingStays() throws {
    try put("{}")
    // Process 1 always runs.
    let others = folder.appending(path: ".settings.json.unfinished-1")
    try Data("half".utf8).write(to: others)
    try file.replace(with: section("a", 1))
    #expect(names == [".settings.json.unfinished-1", "settings.json"])
  }

  @Test func onlyOneAppAtATimeHasTheFolder() {
    var first = FolderLock(folder: folder, waitsForS: 0)
    #expect(first != nil)
    #expect(FolderLock(folder: folder, waitsForS: 0) == nil)
    first = nil
    #expect(FolderLock(folder: folder, waitsForS: 0) != nil)
    #expect(FolderLock(folder: URL(filePath: "/dev/null/no"), waitsForS: 0) != nil)
  }

  // MARK: What the app does not know

  @Test func unknownKeysSurviveASave() throws {
    try put(
      """
      {"version": 1, "new": [1, 2.5, null, "x", {"y": false}], "big": 9007199254740993,
       "mouse": {"on": true, "speed": {"fast": 3}}}
      """)
    var keeper = keeper()
    var settings = keeper.settings
    settings[section: "mouse"].set("on", to: false)
    settings[section: "trackpad"][section: "tap"].set("window_ms", to: 400)
    keeper.change(to: settings)

    let saved = try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? NSDictionary)
    let expected = try JSONSerialization.jsonObject(
      with: Data(
        """
        {"version": 1, "new": [1, 2.5, null, "x", {"y": false}], "big": 9007199254740993,
         "mouse": {"on": false, "speed": {"fast": 3}}, "trackpad": {"tap": {"window_ms": 400}}}
        """.utf8))
    #expect(saved.isEqual(expected))
  }

  @Test func aValueOfTheWrongKindIsNone() throws {
    try put(#"{"flag": 1, "number": "1", "text": 1, "texts": "x", "section": 5}"#)
    let settings = keeper().settings
    #expect(settings.flag("flag") == nil)
    #expect(settings.number("number") == nil)
    #expect(settings.text("text") == nil)
    #expect(settings.texts("texts") == nil)
    #expect(settings[section: "section"] == SettingsSection())

    var usual = SettingsSection()
    usual.set("flag", to: true)
    usual.set("number", to: 0.5)
    usual.set("text", to: "")
    usual.set("texts", to: [""])
    usual.set("missing", to: 1)
    usual[section: "section"].set("inside", to: 1)
    #expect(
      settings.ofAnotherKind(than: usual) == ["flag", "number", "section", "text", "texts"])
    #expect(usual.ofAnotherKind(than: usual) == [])
    usual[section: "section"].set("inside", to: "1")
    usual.set("number", to: 1)
    var good = usual
    good[section: "section"].set("inside", to: 1)
    #expect(usual.ofAnotherKind(than: good) == ["section.inside"])
  }
}

extension SettingsKeeper {
  fileprivate mutating func change(to settings: SettingsSection) { change { $0 = settings } }
}
