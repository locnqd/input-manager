import Darwin
import Foundation

/// Keeps a second copy of the app away from the same settings: each would undo
/// the changes of the other. macOS lets go of it when the app ends, however it
/// ends.
public final class FolderLock: Sendable {
  private let file: Int32

  /// Nothing if another app has the folder. Waits a little for one that is just
  /// quitting. If the folder cannot be written, no app can change anything in
  /// it, so there is nothing to lock.
  public init?(folder: URL, waitsForS: Double = 2) {
    try? FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    file = open(
      folder.appending(path: ".in-use").path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard file >= 0 else { return }
    let end = Date(timeIntervalSinceNow: waitsForS)
    while flock(file, LOCK_EX | LOCK_NB) != 0, errno == EWOULDBLOCK || errno == EINTR {
      if Date() >= end {
        close(file)
        return nil
      }
      usleep(50_000)
    }
  }

  deinit { if file >= 0 { close(file) } }
}
