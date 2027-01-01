import Darwin
import Foundation

/// The settings file on the disk. It is always whole: new contents go into a
/// second file, which takes the place of the first only when all of it is safe.
/// Only the user can read it.
public struct SettingsFile: Sendable {
  /// Goes up only when an older app would misread the file.
  public static let version = 1
  /// Far more than any settings need.
  static let mostBytes = 1_000_000

  public enum Contents: Equatable, Sendable {
    case nothing
    case settings(SettingsSection)
    /// It is no JSON, or not what a settings file looks like.
    case broken
    /// A newer app wrote it.
    case newer
    /// It is there, but macOS does not hand it out.
    case outOfReach(String)
  }

  public struct Problem: Error, Equatable, Sendable {
    /// In the words of macOS, such as "No space left on device".
    public var message: String
  }

  public let url: URL
  /// Tests put in one that fails half way.
  var write: @Sendable (Int32, UnsafeRawBufferPointer) -> Int = {
    Darwin.write($0, $1.baseAddress, $1.count)
  }

  /// Returns when the disk holds the file. Else a power cut could leave the new
  /// name on an empty one.
  var makeSure: @Sendable (Int32) -> Bool = { fcntl($0, F_FULLFSYNC) == 0 || fsync($0) == 0 }

  public init(folder: URL) {
    url = folder.appending(path: "settings.json")
  }

  public func read() -> Contents { look().contents }

  /// Also hands out the bytes, if there are any.
  func look() -> (contents: Contents, data: Data?) {
    do {
      guard let data = try load() else { return (.nothing, nil) }
      return (Self.understand(data), data)
    } catch {
      return (.outOfReach(error.message), nil)
    }
  }

  private static func understand(_ data: Data) -> Contents {
    guard data.count <= mostBytes,
      let settings = try? JSONDecoder().decode(SettingsSection.self, from: data)
    else { return .broken }
    guard settings.values["version"] != nil else { return .settings(settings) }
    guard let version = settings.number("version") else { return .broken }
    return version > Double(Self.version) ? .newer : .settings(settings)
  }

  /// Returns what the file holds now. If it fails, the file is as it was.
  /// `keepsCopy` leaves one of the old file under a dated name.
  @discardableResult
  public func replace(
    with settings: SettingsSection, keepsCopy: Bool = false
  ) throws(Problem) -> Data {
    var settings = settings
    settings.set("version", to: Double(Self.version))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard var data = try? encoder.encode(settings) else {
      throw Problem(message: "The settings cannot be written as JSON")
    }
    data.append(UInt8(ascii: "\n"))

    try askWhetherReadOnly()
    let target = try target()
    let folder = target.deletingLastPathComponent()
    try ask(mkdirIfMissing(folder))
    removeLeftovers(in: folder)
    let unfinished = folder.appending(path: "\(Self.unfinished)\(getpid())").path
    unlink(unfinished)
    let file = open(unfinished, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    try ask(file >= 0)
    var copy: String?
    do {
      defer { close(file) }
      try fill(file, with: data)
      if keepsCopy { copy = try giveDatedName(to: target, self.copy) }
      try ask(rename(unfinished, target.path) == 0)
      return data
    } catch {
      unlink(unfinished)
      // Or each try would leave one more.
      if let copy { unlink(folder.appending(path: copy).path) }
      throw error
    }
  }

  /// Leaves nothing half behind, and removes only what it made itself. Takes
  /// over no lock and no access rules: they could forbid to remove the copy.
  /// Returns when the disk holds it, as the old file goes away right after.
  func copy(_ old: String, to new: String) -> Bool {
    let source = open(old, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
    guard source >= 0 else { return false }
    defer { close(source) }
    let file = open(new, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
    guard file >= 0 else { return false }
    defer { close(file) }
    let parts = copyfile_flags_t(COPYFILE_STAT | COPYFILE_XATTR | COPYFILE_DATA)
    let isWhole = fcopyfile(source, file, nil, parts) == 0 && makeSure(file)
    let reason = errno
    fchflags(file, 0)
    if !isWhole { unlink(new) }
    errno = reason
    return isWhole
  }

  /// Gives the file a dated name and returns it, such as
  /// "settings 2027-01-31 18.05.09.json". What has that name already stays. If
  /// the user put a link there, the file that it leads to gets the name, in its
  /// own folder. A link that leads nowhere gets it itself.
  public func keepAside(now: Date = Date()) throws(Problem) -> String {
    try giveDatedName(to: (try? target()) ?? url, now: now) {
      renamex_np($0, $1, UInt32(RENAME_EXCL)) == 0
    }
  }

  /// Another file could take the place of a read-only one all the same, but
  /// whoever made it so wants to keep it. macOS says EPERM of a locked one.
  func askWhetherReadOnly() throws(Problem) {
    if access(url.path, W_OK) != 0, errno == EACCES || errno == EPERM {
      throw Problem(message: "“settings.json” is read-only or locked")
    }
  }

  /// `give` gets the path of the file and the new one, where nothing may be
  /// replaced.
  private func giveDatedName(
    to file: URL, now: Date = Date(), _ give: (String, String) -> Bool
  ) throws(Problem) -> String {
    let time = now.formatted(
      .verbatim(
        """
        \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \
        \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\
        \(second: .twoDigits)
        """, locale: Locale(identifier: "en_US_POSIX"), timeZone: .current,
        calendar: Calendar(identifier: .gregorian)))
    for number in 1...100 {
      let name = "settings \(time)\(number == 1 ? "" : " (\(number))").json"
      let place = file.deletingLastPathComponent().appending(path: name)
      if give(file.path, place.path) { return name }
      if errno != EEXIST { break }
    }
    throw lastProblem()
  }

  /// Nothing if there is no file.
  private func load() throws(Problem) -> Data? {
    // Without waiting, as it may be a pipe.
    let file = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
    if file < 0, errno == ENOENT {
      _ = try target()
      return nil
    }
    try ask(file >= 0)
    defer { close(file) }
    var about = stat()
    try ask(fstat(file, &about) == 0)
    guard about.st_mode & S_IFMT == S_IFREG else {
      throw Problem(message: "“settings.json” is no file")
    }
    var data = Data()
    var part = [UInt8](repeating: 0, count: 65_536)
    while data.count <= Self.mostBytes {
      let count = Darwin.read(file, &part, part.count)
      if count < 0, errno == EINTR { continue }
      try ask(count >= 0)
      if count == 0 { break }
      data.append(contentsOf: part[..<count])
    }
    return data
  }

  /// Where something happens when the file changes: its folder, and that of the
  /// file that a link leads to.
  var folders: [String] {
    let own = url.deletingLastPathComponent().path
    let linked = (try? target())?.deletingLastPathComponent().path
    return Set([own, linked].compactMap { $0 }.map(Self.realPath)).sorted()
  }

  private static func realPath(_ path: String) -> String {
    guard let real = realpath(path, nil) else { return path }
    defer { free(real) }
    return String(cString: real)
  }

  /// The file itself, also if the user put a link to it there.
  private func target() throws(Problem) -> URL {
    if let path = realpath(url.path, nil) {
      defer { free(path) }
      return URL(filePath: String(cString: path))
    }
    var about = stat()
    if lstat(url.path, &about) == 0, about.st_mode & S_IFMT == S_IFLNK {
      throw Problem(message: "The link “settings.json” leads nowhere")
    }
    return url
  }

  /// Each running app has its own name for a file that is not finished.
  private static let unfinished = ".settings.json.unfinished-"

  /// What an app left that was killed while it wrote.
  private func removeLeftovers(in folder: URL) {
    for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
      guard name.hasPrefix(Self.unfinished),
        let app = pid_t(name.dropFirst(Self.unfinished.count)), app > 0,
        kill(app, 0) != 0, errno == ESRCH
      else { continue }
      unlink(folder.appending(path: name).path)
    }
  }

  private func fill(_ file: Int32, with data: Data) throws(Problem) {
    var written = 0
    while written < data.count {
      let count = data.withUnsafeBytes {
        write(file, UnsafeRawBufferPointer(rebasing: $0[written...]))
      }
      if count < 0, errno == EINTR { continue }
      try ask(count > 0)
      written += count
    }
    try ask(makeSure(file))
  }

  private func mkdirIfMissing(_ folder: URL) -> Bool {
    if mkdir(folder.path, 0o700) == 0 || errno == EEXIST { return true }
    guard errno == ENOENT else { return false }
    return mkdirIfMissing(folder.deletingLastPathComponent()) && mkdir(folder.path, 0o700) == 0
  }

  private func ask(_ didWork: Bool) throws(Problem) {
    if !didWork { throw lastProblem() }
  }

  private func lastProblem() -> Problem {
    Problem(message: String(cString: strerror(errno)))
  }
}
