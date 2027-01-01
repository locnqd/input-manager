import SwiftUI

/// The small panel below the icon.
struct PanelView: View {
  let model: AppModel
  let keys: PanelKeys

  var body: some View {
    PanelSheet(content: model.panel, hasKeys: keys.reachThePanel, obey: model.obey)
  }
}

/// The looks of a `PanelContent`: like the Wi-Fi menu of macOS.
struct PanelSheet: View {
  let content: PanelContent
  /// Without them, the rows show none: ⌘Q would quit the app in front.
  let hasKeys: Bool
  let obey: (PanelCommand) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Toggle(isOn: Binding(get: { content.isEnabled }, set: { obey(.setEnabled($0)) })) {
        Text("Input Manager").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
      }
      .toggleStyle(.switch)
      .controlSize(.small)
      .accessibilityLabel("Input Manager enabled")
      .padding(.horizontal, PanelRow.inset)
      .padding(.vertical, 4)
      ForEach(content.notices) { notice in
        NoticeView(notice: notice, obey: obey).padding(.horizontal, 4).padding(.top, 6)
      }
      line
      Text("Devices")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, PanelRow.inset)
        .padding(.bottom, 2)
      ForEach(content.modules) { module in ModuleRow(module: module, obey: obey) }
      line
      MenuRow(title: "Settings…", key: hasKeys ? "," : nil) { obey(.openSettings) }
      MenuRow(title: "Quit Input Manager", key: hasKeys ? "q" : nil) { obey(.quit) }
    }
    .padding(6)
    .frame(width: 300)
  }

  private var line: some View {
    Divider().padding(.horizontal, PanelRow.inset).padding(.vertical, 6)
  }
}

/// A click anywhere on it switches the module on or off.
private struct ModuleRow: View {
  let module: PanelContent.Module
  let obey: (PanelCommand) -> Void

  private var isOn: Binding<Bool> {
    Binding {
      module.isOn
    } set: {
      obey(.setModule(module.id, isOn: $0))
    }
  }

  var body: some View {
    Button {
      isOn.wrappedValue.toggle()
    } label: {
      HStack(spacing: 10) {
        Image(systemName: module.symbol)
          .font(.system(size: 14, weight: .medium))
          .foregroundStyle(module.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
          .frame(width: 28, height: 28)
          .background(module.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
        VStack(alignment: .leading, spacing: 1) {
          Text(module.title)
          StateLabel(module: module)
        }
      }
    }
    .buttonStyle(PanelRow())
    // To VoiceOver it is what it does: a switch.
    .accessibilityRepresentation {
      Toggle(isOn: isOn) {
        Text(module.title)
        Text(module.state)
      }
      .toggleStyle(.switch)
      .accessibilityLabel(module.title)
      .accessibilityHint(module.state)
    }
    if let button = module.button {
      Button(button.title) { obey(button.command) }
        .controlSize(.small)
        .accessibilityLabel("\(button.title): \(module.title)")
        // Below the name.
        .padding(.leading, PanelRow.inset + 38)
        .padding(.vertical, 4)
    }
  }
}

/// Looks and works like a line of a menu, with its key.
private struct MenuRow: View {
  let title: String
  let key: KeyEquivalent?
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack {
        Text(title)
        Spacer()
        if let key {
          Text("⌘\(String(key.character).uppercased())")
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
      }
    }
    .buttonStyle(PanelRow())
    .keyboardShortcut(key.map { KeyboardShortcut($0, modifiers: .command) })
  }
}

/// The whole width takes the click, and it lights up under the pointer.
private struct PanelRow: ButtonStyle {
  static let inset = 8.0
  @State private var isUnderPointer = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, Self.inset)
      .padding(.vertical, 5)
      .background(
        .quaternary.opacity(configuration.isPressed ? 1 : isUnderPointer ? 0.6 : 0),
        in: .rect(cornerRadius: 6)
      )
      .contentShape(.rect(cornerRadius: 6))
      .onHover { isUnderPointer = $0 }
  }
}

/// How a module is doing, in a few words.
struct StateLabel: View {
  let module: PanelContent.Module

  var body: some View {
    Group {
      if module.hasProblem {
        Label(module.state, systemImage: "exclamationmark.triangle.fill")
      } else {
        Text(module.state)
      }
    }
    .font(.callout)
    .foregroundStyle(.secondary)
    .fixedSize(horizontal: false, vertical: true)
  }
}

/// Something that the user should know, with what can be done about it.
struct NoticeView: View {
  let notice: PanelContent.Notice
  let obey: (PanelCommand) -> Void

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: notice.isWarning ? "exclamationmark.triangle.fill" : "info.circle.fill")
        .foregroundStyle(notice.isWarning ? AnyShapeStyle(.orange) : AnyShapeStyle(.tint))
        .accessibilityLabel(notice.isWarning ? "Warning" : "Note")
      VStack(alignment: .leading, spacing: 8) {
        Text(notice.text).fixedSize(horizontal: false, vertical: true)
        ForEach(notice.buttons, id: \.title) { button in
          Button(button.title) { obey(button.command) }
        }
      }
      Spacer(minLength: 0)
    }
    .font(.callout)
    .padding(10)
    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
  }
}
