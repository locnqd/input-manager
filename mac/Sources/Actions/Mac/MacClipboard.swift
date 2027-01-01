import AppKit

/// The clipboard that all apps share.
public struct MacClipboard: Clipboard {
  private let name: NSPasteboard.Name

  /// Another name than the usual one is a clipboard that nobody else uses.
  public init(name: NSPasteboard.Name = .general) { self.name = name }

  private var pasteboard: NSPasteboard { NSPasteboard(name: name) }

  public var isReadable: Bool { pasteboard.accessBehavior == .alwaysAllow }
  public var changeCount: Int { pasteboard.changeCount }
  public var text: String? { pasteboard.string(forType: .string) }
  public var isEmpty: Bool { pasteboard.types?.isEmpty ?? true }

  public func contents() -> ClipboardContents? {
    // Without an answer it is not empty, but out of reach.
    guard let items = pasteboard.pasteboardItems else { return isEmpty ? .init() : nil }
    guard isEmpty == items.isEmpty else { return nil }
    let read = items.map { item in item.types.map { Self.read($0, of: item) } }
    guard !read.contains(where: { $0.contains(nil) }) else { return nil }
    return ClipboardContents(items: read.map { $0.compactMap(\.self) })
  }

  private static func read(
    _ type: NSPasteboard.PasteboardType, of item: NSPasteboardItem
  ) -> ClipboardContents.Form? {
    let data = item.data(forType: type) ?? (type.isMarker ? Data() : nil)
    return data.map { ClipboardContents.Form(type: type.rawValue, data: $0) }
  }

  public func replace(with contents: ClipboardContents) {
    let items = contents.items.filter { !$0.isEmpty }.map { forms in
      let item = NSPasteboardItem()
      for form in forms {
        item.setData(form.data, forType: NSPasteboard.PasteboardType(form.type))
      }
      return item
    }
    pasteboard.clearContents()
    if !items.isEmpty { pasteboard.writeObjects(items) }
  }

  /// Reads the clipboard only so that macOS asks the user whether the app may.
  /// Until it has asked once, System Settings does not list the app. Returns
  /// when the user has answered, so never call it where something waits.
  public func letMacOSAsk() {
    _ = pasteboard.pasteboardItems?.first.map { item in item.types.first.map(item.data) }
  }
}

extension NSPasteboard.PasteboardType {
  /// Password managers mark their entries, often with a form that holds
  /// nothing. The mark has to survive, or clipboard histories keep the entry.
  fileprivate var isMarker: Bool { rawValue.hasPrefix("org.nspasteboard.") }
}
