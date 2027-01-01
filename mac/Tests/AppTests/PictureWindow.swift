import AppKit
import SwiftUI

/// A real window that nobody sees: it lies far beside the screen, and takes
/// nothing away from the app in front. Yet it looks as if it were in front.
final class PictureWindow: NSWindow {
  enum Frame {
    case none
    /// Round corners, as macOS gives them to the panel. It has no arrow here.
    case panel
    /// As the settings window.
    case window
  }

  private static let corner = NSPoint(x: -9000, y: -9000)

  init(showing view: some View, size: NSSize?, _ look: ColorScheme, in frame: Frame) {
    super.init(
      contentRect: NSRect(origin: .zero, size: size ?? NSSize(width: 100, height: 100)),
      styleMask: frame == .window
        ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : .borderless,
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    animationBehavior = .none
    appearance = NSAppearance(named: look == .dark ? .darkAqua : .aqua)
    switch frame {
    case .none:
      contentViewController = NSHostingController(
        rootView: view.background(Color(nsColor: .windowBackgroundColor)))
    case .panel:
      backgroundColor = .clear
      isOpaque = false
      hasShadow = true
      contentViewController = NSHostingController(
        rootView: view.background(
          Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 14)))
    case .window:
      contentViewController = NSHostingController(rootView: view)
    }
    setContentSize(size ?? contentView?.fittingSize ?? .zero)
    setFrameOrigin(Self.corner)
  }

  /// With its shadow. macOS lets an app have pictures of its own windows
  /// without the permission to record the screen.
  func photograph() async throws -> NSBitmapImageRep? {
    _ = NSApplication.shared.setActivationPolicy(.prohibited)
    orderBack(nil)
    try await Task.sleep(for: .milliseconds(400))
    // Swift hides this function since macOS 15.
    typealias Photograph =
      @convention(c) (CGRect, UInt32, CGWindowID, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage") else { return nil }
    let image = unsafeBitCast(symbol, to: Photograph.self)(
      .null, CGWindowListOption.optionIncludingWindow.rawValue, CGWindowID(windowNumber), 0)
    return image.map { NSBitmapImageRep(cgImage: $0.takeRetainedValue()) }
  }

  // Else macOS moves it onto the screen.
  override func constrainFrameRect(_ frameRect: NSRect, to _: NSScreen?) -> NSRect { frameRect }

  // What macOS asks before it colours switches and selections. The last four
  // have no public name.
  override var isKeyWindow: Bool { true }
  override var isMainWindow: Bool { true }
  @objc(_hasActiveAppearance) func hasActiveAppearance() -> Bool { true }
  @objc(_hasActiveControls) func hasActiveControls() -> Bool { true }
  @objc(hasKeyAppearance) func hasKeyAppearance() -> Bool { true }
  @objc(hasMainAppearance) func hasMainAppearance() -> Bool { true }
}
