import CoreGraphics
import Foundation

/// Opens the link under the pointer.
struct LinkOpener: Sendable {
  let desktop: any Desktop
  let permit: Permit
  let inBackground: Bool
  let click: @Sendable (CGPoint, CGEventFlags) -> Void
  /// Runs something as an action of its own, if it is still wanted then.
  let later: @Sendable (@escaping @Sendable () -> Permit.Refusal?) -> Void

  /// Says so if it had to give up on the way.
  func openLink(at point: CGPoint) -> Permit.Refusal? {
    guard let app = desktop.frontApp(at: point) else { return permit.refusal }
    let link = desktop.link(at: point, in: app, while: { permit.mayStart })
    guard let link else { return permit.refusal }
    return ifStillWanted(at: point, in: app) { open(link, at: point, in: app) }
  }

  /// Looking for the link can take long, and the user goes on meanwhile. Asking
  /// which window is there can take a moment too, so the permit comes last.
  private func ifStillWanted(
    at point: CGPoint, in app: FrontApp, _ act: () -> Void
  ) -> Permit.Refusal? {
    let isThere = desktop.frontApp(at: point) == app
    if let refusal = permit.refusal { return refusal }
    if isThere { act() }
    return nil
  }

  private func open(_ link: Link, at point: CGPoint, in app: FrontApp) {
    // Without a full address, only a real click finds the way.
    guard let url = link.url, let scheme = url.scheme?.lowercased() else {
      return clickLink(at: point)
    }
    guard ["http", "https"].contains(scheme), !(url.host() ?? "").isEmpty else { return }

    switch (app.isBrowser, inBackground) {
    case (false, _):
      desktop.openInDefaultBrowser(url, inBackground: inBackground)
    case (true, true):
      // Browsers show a tab at once if another app opens it, but not after a
      // click.
      clickLink(at: point)
    case (true, false):
      desktop.open(url, in: app) {
        later { ifStillWanted(at: point, in: app) { clickLink(at: point) } }
      }
    }
  }

  /// Browsers open a new tab for a click with ⌘, and show it with ⇧ as well.
  private func clickLink(at point: CGPoint) {
    click(point, inBackground ? .maskCommand : [.maskCommand, .maskShift])
  }
}
