import ModuleKit
import SettingsStorage
import SwiftUI

struct SettingsView: View {
  let model: AppModel
  let file: URL
  let showFile: () -> Void
  /// The id of a module, or nothing for the page of the app.
  @State private var page: String?

  init(model: AppModel, file: URL, page: String? = nil, showFile: @escaping () -> Void) {
    self.model = model
    self.file = file
    self.showFile = showFile
    _page = State(initialValue: page ?? model.entries.first?.id ?? Self.appPage)
  }

  static let appPage = "app"

  var body: some View {
    NavigationSplitView {
      List(selection: $page) {
        ForEach(model.entries, id: \.id) { entry in
          Label(entry.pageTitle, systemImage: entry.symbol).tag(entry.id)
        }
        Label("App", systemImage: "gearshape").tag(Self.appPage)
      }
      .navigationSplitViewColumnWidth(170)
    } detail: {
      SettingsPage(model: model, page: page ?? Self.appPage, file: file, showFile: showFile)
    }
    .frame(minWidth: 640, minHeight: 420)
  }
}

/// One page, without the list beside it.
struct SettingsPage: View {
  let model: AppModel
  let page: String
  let file: URL
  let showFile: () -> Void

  var body: some View {
    Form {
      if let trouble = model.fileNotice {
        NoticeView(notice: trouble, obey: model.obey)
      }
      if let entry = model.entries.first(where: { $0.id == page }) {
        ModuleSwitch(model: model, entry: entry)
        entry.page(section(of: entry.id))
      } else {
        AppPage(model: model, file: file, showFile: showFile)
      }
    }
    .formStyle(.grouped)
    .navigationTitle(title)
  }

  private var title: String {
    model.entries.first { $0.id == page }?.pageTitle ?? "App"
  }

  private func section(of id: String) -> Binding<SettingsSection> {
    Binding {
      model.settings.file[section: id]
    } set: { section in
      model.change { $0.file[section: id] = section }
    }
  }
}

private struct ModuleSwitch: View {
  let model: AppModel
  let entry: any ModuleEntry

  var body: some View {
    Section {
      Toggle(isOn: isOn) {
        Text(entry.title)
        if let module = model.panel.modules.first(where: { $0.id == entry.id }) {
          StateLabel(module: module)
        }
      }
    }
  }

  private var isOn: Binding<Bool> {
    Binding {
      model.settings.isOn(entry)
    } set: {
      model.obey(.setModule(entry.id, isOn: $0))
    }
  }
}
