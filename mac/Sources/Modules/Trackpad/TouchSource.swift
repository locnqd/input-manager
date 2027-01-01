import Host

/// Where touches come from: the real trackpads, or made-up ones.
public protocol TouchSource: AnyObject {
  /// `report` may be called from any thread. The contacts are only there while
  /// it runs.
  func start(_ report: @escaping @Sendable (RawTouch) -> Void) throws(ModuleProblem)
  func stop()
  /// Whether the trackpads that are there now are not the ones that it opened.
  func hasOtherDevices() -> Bool
}

/// One report of a trackpad, as macOS hands it over.
public struct RawTouch {
  public var device: UInt64
  /// `count` records in a row. `ContactReader` knows how they look.
  public var contacts: UnsafeRawPointer?
  public var count: Int32
  /// By the clock of the trackpad.
  public var seconds: Double

  public init(device: UInt64, contacts: UnsafeRawPointer?, count: Int32, seconds: Double) {
    self.device = device
    self.contacts = contacts
    self.count = count
    self.seconds = seconds
  }
}
