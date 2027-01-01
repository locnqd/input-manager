import InputCore

/// The Rust core, as the Host uses it. Tests put in one that fails.
public protocol Recognizer: AnyObject {
  func touch(
    atMs: Double, device: UInt64, fingers: Int32, points: [Point]
  ) throws -> [Command]
  func wake(atMs: Double) throws -> [Command]
}

extension GestureCore: Recognizer {}
