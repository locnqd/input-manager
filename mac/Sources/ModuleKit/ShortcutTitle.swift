import Actions
import Carbon.HIToolbox
import CoreGraphics

extension Shortcut {
  /// As menus write it, such as "⇧⌘T". Letters are those of the keyboard
  /// layout in use.
  @MainActor public var title: String {
    let signs: [(CGEventFlags, String)] = [
      (.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘"),
    ]
    return signs.filter { modifiers.contains($0.0) }.map(\.1).joined() + keyTitle
  }

  @MainActor private var keyTitle: String {
    Self.specialKeys[Int(keyCode)] ?? KeyboardLayout.letter(of: keyCode) ?? "Key \(keyCode)"
  }

  private static let specialKeys: [Int: String] = [
    kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
    kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
    kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
    kVK_ANSI_KeypadEnter: "⌤",
    kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
    kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
    kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
  ]

}

/// The keyboard layout in use.
@MainActor public enum KeyboardLayout {
  /// What a key writes, such as "Q". Nothing if it writes nothing to see.
  public static func letter(of keyCode: CGKeyCode) -> String? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
      let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    let layout = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
    guard let bytes = CFDataGetBytePtr(layout) else { return nil }
    var deadKeys: UInt32 = 0
    var length = 0
    var characters = [UniChar](repeating: 0, count: 4)
    let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) {
      UCKeyTranslate(
        $0, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
        OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length,
        &characters)
    }
    let text = String(decoding: characters.prefix(length), as: UTF16.self)
    guard status == noErr, !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
    return text.uppercased()
  }
}
