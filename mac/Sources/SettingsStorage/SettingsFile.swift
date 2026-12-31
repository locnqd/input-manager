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

  public init(folder: URL) {
    url = folder.appending(path: "settings.json")
  }

  public func read() -> Contents {
    let data: Data
    do {
      let file = try FileHandle(forReadingFrom: url)
      defer { try? file.close() }
      data = try file.read(upToCount: Self.mostBytes + 1) ?? Data()
    } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
      return .nothing
    } catch {
      let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? POSIXError
      return .outOfReach(
        cause.map { String(cString: strerror($0.code.rawValue)) } ?? error.localizedDescription)
    }
    guard data.count <= Self.mostBytes,
      let settings = try? JSONDecoder().decode(SettingsSection.self, from: data)
    else { return .broken }
    guard settings.values["version"] != nil else { return .settings(settings) }
    guard let version = settings.number("version") else { return .broken }
    return version > Double(Self.version) ? .newer : .settings(settings)
  }

  /// If it fails, the file is as it was.
  public func replace(with settings: SettingsSection) throws(Problem) {
    var settings = settings
    settings.set("version", to: Double(Self.version))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    guard var data = try? encoder.encode(settings) else {
      throw Problem(message: "The settings cannot be written as JSON")
    }
    data.append(UInt8(ascii: "\n"))

    // If the user put a link there, the file that it leads to is replaced.
    let target = url.resolvingSymlinksInPath()
    let folder = target.deletingLastPathComponent()
    try ask(mkdirIfMissing(folder))
    let unfinished = folder.appending(path: ".settings.json.unfinished").path
    // Left over if the app was killed while it wrote.
    unlink(unfinished)
    let file = open(unfinished, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    try ask(file >= 0)
    do {
      defer { close(file) }
      try fill(file, with: data)
      try ask(rename(unfinished, target.path) == 0)
    } catch {
      unlink(unfinished)
      throw error
    }
  }

  /// Gives the file a dated name and returns it, such as
  /// "settings 2027-01-31 18.05.09.json". What has that name already stays.
  public func keepAside(now: Date = Date()) throws(Problem) -> String {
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
      let place = url.deletingLastPathComponent().appending(path: name)
      if renamex_np(url.path, place.path, UInt32(RENAME_EXCL)) == 0 { return name }
      if errno != EEXIST { break }
    }
    throw lastProblem()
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
    // Else a power cut could leave the new name on an empty file.
    try ask(fcntl(file, F_FULLFSYNC) == 0 || fsync(file) == 0)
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
