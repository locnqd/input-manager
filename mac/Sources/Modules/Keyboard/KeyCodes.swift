import Carbon.HIToolbox
import InputCore
import ModuleKit

/// From the number that macOS gives a key that is pressed, to the key, and to
/// what it is called on a page.
extension Key {
  private static let codes: [String: Int] = {
    var codes: [String: Int] = [
      "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5,
      "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9, "0": kVK_ANSI_0,
      "return": kVK_Return, "escape": kVK_Escape, "delete": kVK_Delete, "tab": kVK_Tab,
      "space": kVK_Space, "minus": kVK_ANSI_Minus, "equal": kVK_ANSI_Equal,
      "left_bracket": kVK_ANSI_LeftBracket, "right_bracket": kVK_ANSI_RightBracket,
      "backslash": kVK_ANSI_Backslash, "semicolon": kVK_ANSI_Semicolon, "quote": kVK_ANSI_Quote,
      "grave": kVK_ANSI_Grave, "comma": kVK_ANSI_Comma, "period": kVK_ANSI_Period,
      "slash": kVK_ANSI_Slash, "caps_lock": kVK_CapsLock,
      "help": kVK_Help, "home": kVK_Home, "page_up": kVK_PageUp,
      "forward_delete": kVK_ForwardDelete, "end": kVK_End, "page_down": kVK_PageDown,
      "right_arrow": kVK_RightArrow, "left_arrow": kVK_LeftArrow, "down_arrow": kVK_DownArrow,
      "up_arrow": kVK_UpArrow, "menu": kVK_ContextualMenu,
      "keypad_clear": kVK_ANSI_KeypadClear, "keypad_slash": kVK_ANSI_KeypadDivide,
      "keypad_star": kVK_ANSI_KeypadMultiply, "keypad_minus": kVK_ANSI_KeypadMinus,
      "keypad_plus": kVK_ANSI_KeypadPlus, "keypad_enter": kVK_ANSI_KeypadEnter,
      "keypad_period": kVK_ANSI_KeypadDecimal, "keypad_equal": kVK_ANSI_KeypadEquals,
      "keypad_comma": kVK_JIS_KeypadComma, "iso_section": kVK_ISO_Section,
      "jis_underscore": kVK_JIS_Underscore, "jis_yen": kVK_JIS_Yen, "jis_kana": kVK_JIS_Kana,
      "jis_eisu": kVK_JIS_Eisu,
      "left_control": kVK_Control, "left_shift": kVK_Shift, "left_option": kVK_Option,
      "left_command": kVK_Command, "right_control": kVK_RightControl,
      "right_shift": kVK_RightShift, "right_option": kVK_RightOption,
      "right_command": kVK_RightCommand,
    ]
    let letters = [
      kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G,
      kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N,
      kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U,
      kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z,
    ]
    for (letter, code) in zip("abcdefghijklmnopqrstuvwxyz", letters) { codes["\(letter)"] = code }
    let functionKeys = [
      kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11,
      kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]
    for (place, code) in functionKeys.enumerated() { codes["f\(place + 1)"] = code }
    let keypad = [
      kVK_ANSI_Keypad0, kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4,
      kVK_ANSI_Keypad5, kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
    ]
    for (digit, code) in keypad.enumerated() { codes["keypad_\(digit)"] = code }
    return codes
  }()

  private static let byCode = Dictionary(
    uniqueKeysWithValues: all.compactMap { key in codes[key.name].map { ($0, key) } })

  /// macOS swaps the numbers of two keys on a European keyboard: the one below
  /// Escape and the one beside the left Shift.
  private static func swapped(_ code: Int) -> Int {
    switch code {
    case kVK_ANSI_Grave: kVK_ISO_Section
    case kVK_ISO_Section: kVK_ANSI_Grave
    default: code
    }
  }

  /// Nothing for a key that cannot be changed, such as fn.
  init?(code: UInt16, onISOKeyboard isISO: Bool) {
    guard let key = Self.byCode[isISO ? Self.swapped(Int(code)) : Int(code)] else { return nil }
    self = key
  }

  /// Such as "Left Command ⌘". Letters and signs are those of the keyboard
  /// layout in use.
  @MainActor var title: String {
    if let title = Self.titles[name] { return title }
    if name.hasPrefix("keypad_") { return "Keypad \(name.dropFirst(7).capitalized)" }
    if let code = Self.codes[name], name.count == 1 || Self.signs.contains(name),
      let letter = KeyboardLayout.letter(of: CGKeyCode(code))
    {
      return letter
    }
    return name.split(separator: "_").map(\.capitalized).joined(separator: " ")
  }

  private static let signs: Set = [
    "minus", "equal", "left_bracket", "right_bracket", "backslash", "semicolon", "quote", "grave",
    "comma", "period", "slash",
  ]

  private static let titles = [
    "return": "Return ↩", "escape": "Escape ⎋", "delete": "Delete ⌫", "tab": "Tab ⇥",
    "caps_lock": "Caps Lock ⇪", "forward_delete": "Forward Delete ⌦",
    "help": "Help or Insert", "menu": "Menu",
    "right_arrow": "Right Arrow →", "left_arrow": "Left Arrow ←", "down_arrow": "Down Arrow ↓",
    "up_arrow": "Up Arrow ↑",
    "keypad_clear": "Clear or Num Lock", "keypad_slash": "Keypad /", "keypad_star": "Keypad *",
    "keypad_minus": "Keypad -", "keypad_plus": "Keypad +", "keypad_enter": "Keypad Enter ⌤",
    "keypad_period": "Keypad .", "keypad_equal": "Keypad =", "keypad_comma": "Keypad ,",
    "iso_section": "Key beside Left Shift", "jis_underscore": "Underscore _", "jis_yen": "Yen ¥",
    "jis_kana": "Kana かな", "jis_eisu": "Eisu 英数",
    "left_control": "Left Control ⌃", "left_shift": "Left Shift ⇧", "left_option": "Left Option ⌥",
    "left_command": "Left Command ⌘", "right_control": "Right Control ⌃",
    "right_shift": "Right Shift ⇧", "right_option": "Right Option ⌥",
    "right_command": "Right Command ⌘",
  ]
}
