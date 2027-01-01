import Actions
import InputCore
import SwiftUI

/// What one gesture does.
public struct GestureRow: View {
  private let gesture: InputCore.Gesture
  @Binding private var action: Action
  @Binding private var shortcut: Shortcut?

  public init(
    _ gesture: InputCore.Gesture, action: Binding<Action>, shortcut: Binding<Shortcut?>
  ) {
    self.gesture = gesture
    _action = action
    _shortcut = shortcut
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      ActionPicker(gesture.title, action: $action)
      if action == .customShortcut {
        HStack {
          if shortcut == nil {
            Text("Does nothing until you record one").foregroundStyle(.secondary)
          }
          Spacer()
          ShortcutRecorder(name: "Shortcut for: \(gesture.title)", shortcut: $shortcut)
        }
      }
    }
  }
}

struct ActionPicker: View {
  private let title: String
  @Binding private var action: Action

  init(_ title: String, action: Binding<Action>) {
    self.title = title
    _action = action
  }

  var body: some View {
    Picker(title, selection: $action) {
      Text(Action.none.title).tag(Action.none)
      ForEach(ActionMenu.groups) { group in
        Section(group.title) {
          ForEach(group.actions, id: \.rawValue) { Text($0.title).tag($0) }
        }
      }
      Section {
        Text(Action.customShortcut.title).tag(Action.customShortcut)
      }
    }
  }
}
