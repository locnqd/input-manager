import Foundation
import InputCore

/// What this app has put into the tables of macOS, on the disk. A table outlives
/// the app, so after a crash only this tells which lines are its own.
struct TableRecord {
  private struct File: Codable {
    struct Line: Codable {
      var from: UInt64
      var to: UInt64
      var pushedAside: UInt64?
    }
    var startOfTheMac: String
    /// By the number of the service.
    var services: [String: [Line]]
  }

  private let url: URL
  private let startOfTheMac: String
  private(set) var lines: [UInt64: [OwnKeyLine]] = [:]
  /// The file is there, but tells nothing.
  let isDamaged: Bool

  /// Empty too if the Mac has started anew since: all tables are gone then.
  init(folder: URL, startOfTheMac: String) {
    url = folder.appending(path: "changed-keys.json")
    self.startOfTheMac = startOfTheMac
    guard let data = try? Data(contentsOf: url) else {
      isDamaged = FileManager.default.fileExists(atPath: url.path)
      return
    }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    guard let file = try? decoder.decode(File.self, from: data) else {
      isDamaged = true
      return
    }
    isDamaged = false
    guard file.startOfTheMac == startOfTheMac else { return }
    for (number, lines) in file.services {
      guard let number = UInt64(number) else { continue }
      self.lines[number] = lines.map {
        OwnKeyLine(KeyLine(from: $0.from, to: $0.to), pushedAside: $0.pushedAside)
      }
    }
  }

  /// Counts only if the disk took it. Nothing is written if nothing is new.
  mutating func put(_ own: [OwnKeyLine], for service: UInt64) throws {
    guard own != lines[service] ?? [] else { return }
    var new = lines
    new[service] = own.isEmpty ? nil : own
    if new.isEmpty {
      do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
    } else {
      try write(new)
    }
    lines = new
  }

  private func write(_ lines: [UInt64: [OwnKeyLine]]) throws {
    let file = File(
      startOfTheMac: startOfTheMac,
      services: Dictionary(
        uniqueKeysWithValues: lines.map { number, own in
          let lines = own.map {
            File.Line(from: $0.line.from, to: $0.line.to, pushedAside: $0.pushedAside)
          }
          return (String(number), lines)
        }))
    let encoder = JSONEncoder()
    encoder.keyEncodingStrategy = .convertToSnakeCase
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    // At once or not at all. It need not outlive a power cut: no table does.
    try encoder.encode(file).write(to: url, options: .atomic)
  }
}
