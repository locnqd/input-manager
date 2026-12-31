import Foundation

/// The clipboard, as the actions use it.
public protocol Clipboard: Sendable {
  /// Goes up with every change, whoever makes it.
  var changeCount: Int { get }
  var text: String? { get }
  var isEmpty: Bool { get }
  func contents() -> ClipboardContents
  func replace(with contents: ClipboardContents)
}

/// Everything on the clipboard, in every form that an app put there.
public struct ClipboardContents: Equatable, Sendable {
  public struct Form: Equatable, Sendable {
    public var type: String
    public var data: Data

    public init(type: String, data: Data) {
      self.type = type
      self.data = data
    }
  }

  /// One list of forms for each item.
  public var items: [[Form]]

  public init(items: [[Form]] = []) {
    self.items = items
  }
}
