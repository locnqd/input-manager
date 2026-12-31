import Host

/// Makes the wheel of a mouse scroll the classic way, although "Natural
/// scrolling" is on for the trackpad. macOS has only one setting for both.
///
/// It never sees a scroll event itself: it only says whether the wheel has to
/// be turned around.
public final class MouseModule: Module {
  public let id = "mouse"
  public let title = "Reverse the mouse wheel"

  private let direction: any ScrollDirection

  public init(direction: any ScrollDirection = SystemScrollDirection()) {
    self.direction = direction
  }

  public func start(
    sending send: @escaping @Sendable (ModuleEvent) -> Void
  ) throws(ModuleProblem) {
    direction.watch { isNatural in send(.scrolling(isNatural ? .turnedWheel : [])) }
  }

  public func stop() {
    direction.stop()
  }
}
