import Foundation

/// A folder for one test. It is not there yet, and goes away with this object.
/// Its name tells whose it is, should it ever be left over.
public final class TestFolder: Sendable {
  public let url = FileManager.default.temporaryDirectory
    .appending(path: "input-manager-test-\(UUID().uuidString)")

  public init() {}

  deinit { try? FileManager.default.removeItem(at: url) }
}
