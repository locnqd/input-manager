import AppKit
import Carbon.HIToolbox
import InputCore

/// Waits for one key, modifier keys too. It is done only when the key is up
/// again: the changes that are paused meanwhile would else catch it half way.
struct KeyCapture: Equatable {
  enum Press: Equatable {
    /// Nothing for a key that cannot be changed.
    case key(code: UInt16, Key?, isDown: Bool)
    /// Caps Lock has no up and down that one could rely on, only on and off.
    case capsLock(isOn: Bool)
    /// A key such as Mute, which macOS hands over as something else.
    case mediaKey
  }

  enum Step: Equatable {
    case waiting
    case held(Key, code: UInt16)
    /// It would stay on, and maybe no key could switch it off any more.
    case capsLockIsOn
    /// The last key cannot be changed. It still waits for another.
    case notThatOne
  }

  private(set) var step = Step.waiting

  /// Returns the key once it is up.
  mutating func take(_ press: Press) -> Key? {
    switch (step, press) {
    case (.waiting, .key(let code, let key, isDown: true)),
      (.notThatOne, .key(let code, let key, isDown: true)):
      step = key.map { .held($0, code: code) } ?? .notThatOne
    case (.waiting, .mediaKey), (.notThatOne, .mediaKey): step = .notThatOne
    case (.held(let key, let held), .key(let code, _, isDown: false)) where code == held:
      return key
    case (.held, _): break
    case (_, .capsLock(isOn: true)): step = .capsLockIsOn
    case (_, .capsLock(isOn: false)): return Key(named: "caps_lock")
    case (_, .key), (_, .mediaKey): break
    }
    return nil
  }
}

extension KeyCapture.Press {
  static let events: NSEvent.EventTypeMask = [.keyDown, .keyUp, .flagsChanged, .systemDefined]

  /// Which bit says that a modifier key is down, for left and right apart. These
  /// are the NX_DEVICE… masks of IOLLEvent.h.
  private static let bits: [Int: UInt] = [
    kVK_Control: 0x1, kVK_Shift: 0x2, kVK_RightShift: 0x4, kVK_Command: 0x8,
    kVK_RightCommand: 0x10, kVK_Option: 0x20, kVK_RightOption: 0x40, kVK_RightControl: 0x2000,
    kVK_Function: NSEvent.ModifierFlags.function.rawValue,
  ]

  /// Nothing for an event that tells of no key that was pressed just now.
  init?(_ event: NSEvent) {
    switch event.type {
    case .keyDown where event.isARepeat: return nil
    case .keyDown, .keyUp:
      self = .key(code: event.keyCode, Key(of: event), isDown: event.type == .keyDown)
    case .flagsChanged where Int(event.keyCode) == kVK_CapsLock:
      self = .capsLock(isOn: event.modifierFlags.contains(.capsLock))
    case .flagsChanged:
      guard let bit = Self.bits[Int(event.keyCode)] else { return nil }
      self = .key(
        code: event.keyCode, Key(of: event), isDown: event.modifierFlags.rawValue & bit != 0)
    case .systemDefined:
      let mediaKeys: Int16 = 8  // NX_SUBTYPE_AUX_CONTROL_BUTTONS
      guard event.subtype.rawValue == mediaKeys else { return nil }
      self = .mediaKey
    default: return nil
    }
  }
}

extension Key {
  fileprivate init?(of event: NSEvent) {
    let type = event.cgEvent?.getIntegerValueField(.keyboardEventKeyboardType) ?? 0
    let isISO =
      KBGetLayoutType(Int16(truncatingIfNeeded: type)) == PhysicalKeyboardLayoutType(kKeyboardISO)
    self.init(code: event.keyCode, onISOKeyboard: isISO)
  }
}
