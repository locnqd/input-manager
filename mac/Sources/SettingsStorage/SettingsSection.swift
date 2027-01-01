import Foundation

/// A part of the settings file: names with their values, or with further
/// sections. Whoever reads names the value that counts if there is none, or if
/// it is of the wrong kind. Whoever writes changes only what it names, so
/// everything else stays in the file.
public struct SettingsSection: Equatable, Sendable {
  var values: [String: JSONValue] = [:]

  public init() {}

  /// An empty section if there is none.
  public subscript(section name: String) -> SettingsSection {
    get {
      guard case .section(let values) = values[name] else { return SettingsSection() }
      var section = SettingsSection()
      section.values = values
      return section
    }
    set { values[name] = .section(newValue.values) }
  }

  public func flag(_ name: String) -> Bool? {
    guard case .flag(let flag) = values[name] else { return nil }
    return flag
  }

  public func number(_ name: String) -> Double? {
    switch values[name] {
    case .whole(let whole): Double(whole)
    case .number(let number): number
    default: nil
    }
  }

  public func text(_ name: String) -> String? {
    guard case .text(let text) = values[name] else { return nil }
    return text
  }

  /// Leaves out what is no text.
  public func texts(_ name: String) -> [String]? {
    guard case .list(let list) = values[name] else { return nil }
    return list.compactMap {
      guard case .text(let text) = $0 else { return nil }
      return text
    }
  }

  public mutating func set(_ name: String, to flag: Bool) {
    values[name] = .flag(flag)
  }

  /// A number that JSON cannot hold is left out, so the usual one counts.
  public mutating func set(_ name: String, to number: Double) {
    if let whole = Int64(exactly: number) {
      values[name] = .whole(whole)
    } else {
      values[name] = number.isFinite ? .number(number) : nil
    }
  }

  public mutating func set(_ name: String, to text: String) {
    values[name] = .text(text)
  }

  public mutating func set(_ name: String, to texts: [String]) {
    values[name] = .list(texts.map(JSONValue.text))
  }

  public mutating func remove(_ name: String) {
    values[name] = nil
  }
}

extension SettingsSection {
  /// The entries, such as "taps.window_ms", that are of another kind than here
  /// in `defaults`. One that has no default is not judged. Lists hold texts.
  public func ofAnotherKind(than defaults: SettingsSection) -> [String] {
    defaults.values.sorted { $0.key < $1.key }.flatMap { name, usual -> [String] in
      switch (usual, values[name]) {
      case (_, nil), (.flag, .flag), (.text, .text),
        (.whole, .whole), (.whole, .number), (.number, .whole), (.number, .number):
        return []
      case (.list, .list(let all)) where all.count == self.texts(name)?.count:
        return []
      case (.section, .section):
        return self[section: name].ofAnotherKind(than: defaults[section: name])
          .map { "\(name).\($0)" }
      default: return [name]
      }
    }
  }

  /// The value of an entry such as "taps.window_ms".
  func value(at entry: String) -> JSONValue? {
    let names = entry.split(separator: ".").map(String.init)
    return names.dropLast().reduce(self) { $0[section: $1] }.values[names.last ?? ""]
  }

  public func has(_ name: String) -> Bool { values[name] != nil }

  /// Everything that stands here, in a steady order.
  public var names: [String] { values.keys.sorted() }

  public func isSection(_ name: String) -> Bool {
    if case .section = values[name] { true } else { false }
  }
}

extension SettingsSection: Codable {
  public init(from decoder: any Decoder) throws {
    values = try decoder.singleValueContainer().decode([String: JSONValue].self)
  }

  public func encode(to encoder: any Encoder) throws {
    var place = encoder.singleValueContainer()
    try place.encode(values)
  }
}
