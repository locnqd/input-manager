import CoreGraphics
import Foundation

/// Opens the link under the pointer.
struct LinkOpener: Sendable {
  let desktop: any Desktop
  let permit: Permit
  let inBackground: Bool
  let click: @Sendable (CGPoint, CGEventFlags) -> Void
  /// Runs something as an action of its own, if it is still wanted then.
  let later: @Sendable (@escaping @Sendable () -> Void) -> Void

  func openLink(at point: CGPoint) {
    guard let app = desktop.frontApp(at: point),
      let link = desktop.link(at: point, in: app, while: { permit.mayStart }),
      // Looking for it can take long, and the user goes on meanwhile.
      permit.mayStart, desktop.frontApp(at: point) == app
    else { return }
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
        later { if desktop.frontApp(at: point) == app { clickLink(at: point) } }
      }
    }
  }

  /// Browsers open a new tab for a click with ⌘, and show it with ⇧ as well.
  private func clickLink(at point: CGPoint) {
    click(point, inBackground ? .maskCommand : [.maskCommand, .maskShift])
  }
}
