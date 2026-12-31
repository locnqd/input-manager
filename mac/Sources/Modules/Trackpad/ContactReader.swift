import InputCore

/// Finds the fingers in the records of a report.
///
/// macOS does not document the records. Each one starts with the number of the
/// report (4 bytes) and its time (at byte 8), and holds the position of the
/// finger at bytes 32 and 36. How long a record is may change with macOS, so it
/// is measured: the number and the time repeat where the next record starts.
struct ContactReader {
  static let timeAt = 8
  static let positionAt = 32
  /// The length on macOS 27.3.
  static let usualLength = 96
  /// Two records of the shortest length are longer than what is looked at.
  static let lengths = stride(from: 72, through: 128, by: 8)

  private var length: Int?

  /// One position for each finger. A position that cannot be read is not a
  /// number, and the core reports it if that goes on.
  mutating func points(in touch: RawTouch) -> [Point] {
    guard let contacts = touch.contacts, touch.count > 0 else { return [] }
    let count = Int(min(touch.count, 32))
    if length == nil, count > 1 { length = Self.measure(contacts) }
    return (0..<count).map { index in
      if index == 0 { return Self.position(in: contacts) }
      guard let length else { return Point(x: .nan, y: .nan) }
      return Self.position(in: contacts + index * length)
    }
  }

  /// Nil if no length fits.
  private static func measure(_ contacts: UnsafeRawPointer) -> Int? {
    let number = contacts.loadUnaligned(as: Int32.self)
    let time = contacts.loadUnaligned(fromByteOffset: timeAt, as: UInt64.self)
    let repeats = lengths.first { length in
      let next = contacts + length
      return next.loadUnaligned(as: Int32.self) == number
        && next.loadUnaligned(fromByteOffset: timeAt, as: UInt64.self) == time
    }
    if time != 0, let repeats { return repeats }
    // Without a number and time to compare, the usual length has to give a
    // believable position.
    let second = position(in: contacts + usualLength)
    let isBelievable =
      (0...1).contains(second.x) && (0...1).contains(second.y) && second.x + second.y > 0.001
    return isBelievable ? usualLength : nil
  }

  private static func position(in contact: UnsafeRawPointer) -> Point {
    Point(
      x: contact.loadUnaligned(fromByteOffset: positionAt, as: Float.self),
      y: contact.loadUnaligned(fromByteOffset: positionAt + 4, as: Float.self))
  }
}
