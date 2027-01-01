#if DEBUG
  import Host
  import InputCore

  /// Every core fails at the same report, so that the whole app shows what it
  /// makes of it. Builds for users do not have this.
  final class FailingCore: Recognizer {
    private let core: GestureCore
    private var reportsLeft: Int

    init(_ settings: Settings, afterReports reports: Int) throws {
      core = try GestureCore(settings: settings)
      reportsLeft = reports
    }

    func touch(
      atMs: Double, device: UInt64, fingers: Int32, points: [Point]
    ) throws -> [Command] {
      guard reportsLeft > 0 else { throw GestureCore.Failure.broken }
      reportsLeft -= 1
      return try core.touch(atMs: atMs, device: device, fingers: fingers, points: points)
    }

    func wake(atMs: Double) throws -> [Command] { try core.wake(atMs: atMs) }
  }
#endif
