import CoreGraphics
import Foundation

/// Opens the link under the pointer.
struct LinkOpener {
  let desktop: any Desktop
  let inBackground: Bool
  let click: (MouseButton, CGPoint, CGEventFlags) -> Void

  func openLink(at point: CGPoint) {
    guard let app = desktop.frontApp(at: point), let link = desktop.link(at: point, in: app)
    else { return }
    // Without a full address, only a real click finds the way.
    guard let url = link.url, let scheme = url.scheme?.lowercased() else {
      return clickLink(at: point)
    }
    guard ["http", "https"].contains(scheme), !(url.host() ?? "").isEmpty else { return }

    switch (app.kind, inBackground) {
    case (.noBrowser, _):
      desktop.openInDefaultBrowser(url, inBackground: inBackground)
    case (_, true):
      // Browsers show a tab at once if another app opens it, but not after a
      // click.
      clickLink(at: point)
    case (_, false):
      if !desktop.open(url, in: app) { clickLink(at: point) }
    }
  }

  /// Browsers open a new tab for a click with ⌘, and show it with ⇧ as well.
  private func clickLink(at point: CGPoint) {
    click(.left, point, inBackground ? .maskCommand : [.maskCommand, .maskShift])
  }
}
