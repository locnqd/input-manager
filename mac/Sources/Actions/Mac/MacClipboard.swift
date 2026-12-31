import AppKit

/// The clipboard that all apps share.
public struct MacClipboard: Clipboard {
  private let name: NSPasteboard.Name

  /// Another name than the usual one is a clipboard that nobody else uses.
  public init(name: NSPasteboard.Name = .general) { self.name = name }

  private var pasteboard: NSPasteboard { NSPasteboard(name: name) }

  public var changeCount: Int { pasteboard.changeCount }
  public var text: String? { pasteboard.string(forType: .string) }
  public var isEmpty: Bool { pasteboard.types?.isEmpty ?? true }

  public func contents() -> ClipboardContents {
    let items = pasteboard.pasteboardItems ?? []
    return ClipboardContents(
      items: items.map { item in
        item.types.compactMap { type in
          let data = item.data(forType: type) ?? (type.isMarker ? Data() : nil)
          return data.map { ClipboardContents.Form(type: type.rawValue, data: $0) }
        }
      })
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
}

extension NSPasteboard.PasteboardType {
  /// Password managers mark their entries, often with a form that holds
  /// nothing. The mark has to survive, or clipboard histories keep the entry.
  fileprivate var isMarker: Bool { rawValue.hasPrefix("org.nspasteboard.") }
}
