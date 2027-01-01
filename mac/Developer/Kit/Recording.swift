import Foundation
import Host
import InputCore

/// Reads a recording of touches. `docs/dev/how-to/compare-recordings.md`
/// describes the format.
public struct Recording: Sendable {
  public struct Prompt: Hashable, Sendable {
    public var number: Int
    public var attempt: Int
  }

  public struct Frame: Sendable {
    public var prompt: Prompt
    public var touch: TouchReport
  }

  public struct Problem: Error, CustomStringConvertible {
    public var description: String
  }

  public private(set) var prompts: [(prompt: Prompt, kind: String)] = []
  public private(set) var redone: Set<Prompt> = []
  public private(set) var frames: [Frame] = []

  public init(_ data: Data) throws {
    let lines = data.split(separator: UInt8(ascii: "\n"))
    for (index, data) in lines.enumerated() {
      let line = try JSONDecoder().decode(Line.self, from: data)
      guard (index == 0) == (line.type == "header") else {
        throw Problem(description: "the first line, and no other, has to be the header")
      }
      try add(line)
    }
  }

  private mutating func add(_ line: Line) throws {
    switch line.type {
    case "header":
      guard line.format == 1 else { throw Problem(description: "unknown format") }
    case "prompt": prompts.append((try line.promptAndAttempt(), line.kind ?? ""))
    case "redo": redone.insert(try line.promptAndAttempt())
    case "frame": frames.append(try line.frame())
    case "end": break
    default: throw Problem(description: "unknown type \(line.type)")
    }
  }

  private struct Line: Decodable {
    var type: String
    var format: Int?
    var prompt: Int?
    var attempt: Int?
    var kind: String?
    var device: UInt64?
    var t: Double?
    var n: Int32?
    /// JSON has no "not a number", so the recording says null.
    var p: [[Float?]]?

    func promptAndAttempt() throws -> Prompt {
      guard let prompt, let attempt else {
        throw Problem(description: "prompt or attempt is missing")
      }
      return Prompt(number: prompt, attempt: attempt)
    }

    func frame() throws -> Frame {
      guard let device, let t, let n, let p, p.allSatisfy({ $0.count == 2 }) else {
        throw Problem(description: "a frame is not complete")
      }
      let points = p.map { Point(x: $0[0] ?? .nan, y: $0[1] ?? .nan) }
      return Frame(
        prompt: try promptAndAttempt(),
        touch: TouchReport(atMs: t * 1000, device: device, fingers: n, points: points))
    }
  }
}
