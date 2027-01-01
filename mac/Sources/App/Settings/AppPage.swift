import InputCore
import ModuleKit
import ServiceManagement
import SwiftUI

/// What does not belong to one module.
struct AppPage: View {
  let model: AppModel
  let file: URL
  @Bindable var place: SettingsPlace
  let showFile: () -> Void

  var body: some View {
    Section {
      Toggle(isOn: opensAtLogin) {
        Text("Open at login")
        Text(loginHelp)
      }
      .disabled(model.loginState == .notHere)
      if model.loginState == .offInSystemSettings {
        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
      }
    }
    Section {
      Toggle(isOn: opensLinksInBackground) {
        Text("Open links in the background")
        Text("The window you are in stays in front when a gesture opens a link.")
      }
    }
    Section {
      Picker("Try an action", selection: $place.actionToTry) {
        ForEach(ActionMenu.groups) { group in
          SwiftUI.Section(group.title) {
            ForEach(group.actions, id: \.rawValue) { Text($0.title).tag($0) }
          }
        }
      }
      LabeledContent {
        Button(model.actionOnTrial == nil ? "Run in 2 Seconds" : "Running Soon…") {
          model.tryAction(place.actionToTry)
        }
        .disabled(!model.panel.isActive || model.actionOnTrial != nil)
      } label: {
        Text(
          model.panel.isActive
            ? "Click, then go to the app that should get it. Nothing has to be touched."
            : "Works only while Input Manager is on and has its permission."
        )
        .foregroundStyle(.secondary)
      }
    }
    Section {
      LabeledContent {
        Button("Restart") { model.restartTouchDetection() }
          .accessibilityLabel("Restart touch detection")
      } label: {
        Text("Touch detection")
        Text("If gestures stopped working, such as after connecting a trackpad.")
      }
    }
    Section {
      LabeledContent {
        Button("Show in Finder", action: showFile)
      } label: {
        Text("Settings file")
        Text(verbatim: (file.path as NSString).abbreviatingWithTildeInPath).textSelection(.enabled)
      }
      LabeledContent("Version", value: Self.version)
    }
  }

  private var opensAtLogin: Binding<Bool> {
    Binding {
      model.loginState == .on
    } set: {
      model.setOpensAtLogin($0)
    }
  }

  private var opensLinksInBackground: Binding<Bool> {
    Binding {
      model.settings.opensLinksInBackground
    } set: { isOn in
      model.change { $0.opensLinksInBackground = isOn }
    }
  }

  private var loginHelp: String {
    if let problem = model.loginProblem { return "macOS refused: \(problem)" }
    return switch model.loginState {
    case .notHere:
      """
      Only if Input Manager is in /Applications, the folder that all users of this Mac share. \
      Move it there first.
      """
    case .offInSystemSettings: "Switched off in System Settings, under Login Items."
    case .on, .off: "Input Manager starts by itself."
    }
  }

  private static let version =
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
}
