import Host
import Synchronization

/// A module whose touches come from a file or a test.
public final class PlayedTouches: Module {
  public let id: String
  public let title = "Played touches"

  /// The other end of the module, for the one who plays.
  public final class Player: Sendable {
    /// Not a bare function: see `MultitouchSource`.
    fileprivate struct Receiver: Sendable {
      let send: @Sendable (ModuleEvent) -> Void
    }
    fileprivate let receiver = Mutex<Receiver?>(nil)
    fileprivate let starts = Mutex(0)

    public init() {}

    public var isOpen: Bool { receiver.withLock { $0 != nil } }
    public var timesStarted: Int { starts.withLock { $0 } }

    public func touch(_ report: TouchReport) {
      receiver.withLock { $0 }?.send(.touch(report))
    }
  }

  private let player: Player
  private let needs: ScrollNeeds
  private let opening: @Sendable () -> Void

  /// Under the id of a real module, it stands in for that one.
  /// `opening` runs before the module listens, as if the device were slow.
  public init(
    id: String = "played", player: Player, needs: ScrollNeeds = [],
    opening: @escaping @Sendable () -> Void = {}
  ) {
    self.id = id
    self.player = player
    self.needs = needs
    self.opening = opening
  }

  public func start(
    sending send: @escaping @Sendable (ModuleEvent) -> Void
  ) throws(ModuleProblem) {
    player.starts.withLock { $0 += 1 }
    opening()
    player.receiver.withLock { $0 = Player.Receiver(send: send) }
    if !needs.isEmpty { send(.scrolling(needs)) }
  }

  public func stop() { player.receiver.withLock { $0 = nil } }
}
