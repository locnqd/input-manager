import CoreServices
import Foundation

/// Tells when somebody may have changed the settings file, in whatever way: an
/// editor can write into it, or put another one in its place.
public final class FileWatch {
  /// Editors save in several steps.
  private static let latencyS = 0.3

  /// Used on its queue only.
  private final class Listener: @unchecked Sendable {
    let queue = DispatchQueue(label: "Settings file")
    let folders: [String]
    let changed: @Sendable () -> Void
    init(_ folders: [String], _ changed: @escaping @Sendable () -> Void) {
      (self.folders, self.changed) = (folders, changed)
    }

    /// macOS also tells of every folder inside. They are not of interest.
    func hear(of paths: [String], flags: UnsafePointer<FSEventStreamEventFlags>) {
      let isOurs = paths.enumerated().contains { index, path in
        flags[index] & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0
          || folders.contains(
            path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path)
      }
      if isOurs { changed() }
    }
  }

  private let file: SettingsFile
  private let changed: @Sendable () -> Void
  private var open: (stream: FSEventStreamRef, listener: Listener)?

  /// `changed` comes from any thread, also after the app itself has saved.
  public init(_ file: SettingsFile, changed: @escaping @Sendable () -> Void) {
    self.file = file
    self.changed = changed
    lookWhere()
  }

  deinit { stop() }

  /// To be called after each change, as a link can lead elsewhere now.
  public func lookWhere() {
    let folders = file.folders
    guard folders != open?.listener.folders else { return }
    stop()
    let listener = Listener(folders, changed)
    var context = FSEventStreamContext()
    context.info = Unmanaged.passUnretained(listener).toOpaque()
    let stream = FSEventStreamCreate(
      nil,
      { _, info, _, paths, flags, _ in
        let paths = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
        Unmanaged<Listener>.fromOpaque(info!).takeUnretainedValue().hear(of: paths, flags: flags)
      }, &context, folders as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
      Self.latencyS,
      UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagWatchRoot))
    guard let stream else { return }
    FSEventStreamSetDispatchQueue(stream, listener.queue)
    FSEventStreamStart(stream)
    open = (stream, listener)
  }

  private func stop() {
    guard let open else { return }
    FSEventStreamStop(open.stream)
    FSEventStreamInvalidate(open.stream)
    FSEventStreamRelease(open.stream)
    // So that no news is under way.
    open.listener.queue.sync {}
    self.open = nil
  }
}
