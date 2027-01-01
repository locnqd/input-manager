import DeveloperKit
import Host
import InputCore
import ScrollGate
import Testing

@testable import InputManager

/// The user takes the permission away and gives it back while the app runs.
/// Nobody opens the menu.
@MainActor struct PermissionTests {
  @MainActor private final class User { var allows = true }

  @Test func theScrollGateFollowsThePermission() async throws {
    let user = User()
    let scrolling = MadeUpTap.Player()
    let host = Host(
      makeCore: { try GestureCore(settings: GestureCore.defaultSettings) },
      runAction: { _, _, _ in },
      scrollGate: ScrollGate(makeTap: { MadeUpTap(player: scrolling) }))
    await host.register(PlayedTouches(player: PlayedTouches.Player(), needs: .heldBack))

    let permission = Permission(everyS: 0.02, isTrusted: { user.allows })
    permission.changed = { [unowned permission] in
      let isGranted = permission.isGranted
      Task { await host.setEnabled(isGranted) }
    }
    permission.check()

    for allows in [true, false, true, false, true] {
      user.allows = allows
      scrolling.allow(allows)
      for _ in 1...500 where scrolling.isOpen != allows {
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(scrolling.isOpen == allows)
    }

    // The gate may notice it first and give up.
    user.allows = false
    scrolling.allow(false)
    scrolling.switchOff()
    #expect(!scrolling.isOpen)
    try await Task.sleep(for: .milliseconds(200))
    user.allows = true
    scrolling.allow(true)
    for _ in 1...500 where !scrolling.isOpen {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(scrolling.isOpen, "it comes back by itself")
    host.shutDown()
  }
}
