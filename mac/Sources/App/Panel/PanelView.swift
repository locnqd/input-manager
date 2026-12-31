import SwiftUI

/// The small panel below the icon.
struct PanelView: View {
  let model: AppModel

  var body: some View { PanelSheet(content: model.panel, obey: model.obey) }
}

/// The looks of a `PanelContent`.
struct PanelSheet: View {
  let content: PanelContent
  let obey: (PanelCommand) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Toggle(isOn: isOn(content.isEnabled) { .setEnabled($0) }) {
        Text("Input Manager").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityLabel("Input Manager enabled")
      ForEach(content.notices) { NoticeView(notice: $0, obey: obey) }
      Divider()
      ForEach(content.modules) { module in ModuleRow(module: module, obey: obey) }
      Divider()
      HStack {
        Button("Settings…") { obey(.openSettings) }
        Spacer()
        Button("Quit") { obey(.quit) }.accessibilityLabel("Quit Input Manager")
      }
    }
    .toggleStyle(.switch)
    .padding(16)
    .frame(width: 320)
  }

  private func isOn(
    _ isOn: Bool, _ command: @escaping (Bool) -> PanelCommand
  ) -> Binding<Bool> {
    Binding {
      isOn
    } set: {
      obey(command($0))
    }
  }

  private struct ModuleRow: View {
    let module: PanelContent.Module
    let obey: (PanelCommand) -> Void

    var body: some View {
      VStack(alignment: .leading, spacing: 4) {
        Toggle(isOn: Binding(get: { module.isOn }, set: { obey(.setModule(module.id, isOn: $0)) }))
        {
          VStack(alignment: .leading, spacing: 2) {
            Text(module.title)
            StateLabel(module: module)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        if module.hasProblem {
          Button("Try Again") { obey(.tryModuleAgain(module.id)) }
            .controlSize(.small)
            .accessibilityLabel("Try \(module.title) again")
        }
      }
    }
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
