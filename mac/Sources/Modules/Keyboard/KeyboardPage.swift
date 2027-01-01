import AppKit
import InputCore
import SettingsStorage
import SwiftUI

/// A group of lines for each keyboard: "this key becomes that key". What has to
/// end with the page is not here but in `KeyboardPageState.whilePageIsShown`: a
/// part of a page may have no view, or scroll away.
struct KeyboardPage: View {
  @Binding var section: SettingsSection
  let state: KeyboardPageState

  private var settings: KeyboardSettings { KeyboardSettings(section) }

  var body: some View {
    Section {
      Text(
        """
        Each keyboard has its own changes. They count while Input Manager runs. Click a field, \
        then press the key. On a PC keyboard, Windows is Command and Alt is Option.
        """
      )
      .foregroundStyle(.secondary)
    }
    PermissionSection(state: state, settings: settings)
    if !state.status.isListed {
      Section { Caution("macOS does not say which keyboards there are.") }
    }
    ForEach(keyboards) { keyboard in
      KeyboardSection(
        keyboard: keyboard, changes: settings.keyboards[keyboard.id]?.changes ?? [],
        state: state, section: $section)
    }
    if keyboards.isEmpty, state.status.isListed {
      Section { Text("No keyboard is connected.").foregroundStyle(.secondary) }
    }
  }

  /// Those that are here first, then those with saved changes.
  private var keyboards: [KeyboardStatus.Keyboard] {
    let here = state.status.connected
    let saved = settings.keyboards.filter { id, _ in !here.contains { $0.id == id } }
    return here
      + saved.sorted { $0.key < $1.key }.map {
        KeyboardStatus.Keyboard(id: $0.key, name: $0.value.name ?? "Keyboard \($0.key)")
      }
  }
}

private struct KeyboardSection: View {
  let keyboard: KeyboardStatus.Keyboard
  let changes: [KeyChange]
  let state: KeyboardPageState
  @Binding var section: SettingsSection

  private var isHere: Bool { state.status.connected.contains { $0.id == keyboard.id } }

  var body: some View {
    Section {
      ForEach(changes, id: \.from) { change in
        line(from: change.from, to: change.to, line: change.from)
      }
      if let draft = state.drafts[keyboard.id] {
        line(from: draft.from, to: draft.to, line: nil)
      } else {
        Button("Change a Key…") { state.addLine(for: keyboard) }
          .accessibilityLabel("Change a key of \(keyboard.name)")
      }
      notes
    } header: {
      Text(keyboard.name)
      if !isHere { Text("Not connected") }
    }
  }

  private func line(from: Key?, to: Key?, line: Key?) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        field(from, .from, of: line)
        Text("becomes").foregroundStyle(.secondary)
        field(to, .to, of: line)
        Spacer()
        Button {
          state.removeLine(line, of: keyboard, in: &section)
        } label: {
          Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Remove the change of \(from?.title ?? "no key yet")")
      }
      if let field = state.field, field.keyboard == keyboard.id, field.line == line {
        Text(hint).font(.callout).foregroundStyle(.secondary)
      } else if let from, from.isRestricted, state.status.inputMonitoring != .allowed {
        Caution("Waits for Input Monitoring.")
      } else if let from, state.waiting(in: changes).contains(from) {
        Caution("Waits too, as it swaps places with a key that needs Input Monitoring.")
      }
    }
    // At the line that the user has just clicked, so it is in view.
    .alert(question, isPresented: isAsking(about: line), presenting: state.question) { question in
      Button("Replace") { state.replace(question, in: &section) }
      Button("Cancel", role: .cancel) { state.leaveAsItIs() }
    }
  }

  private func isAsking(about line: Key?) -> Binding<Bool> {
    Binding {
      state.question.map { $0.keyboard.id == keyboard.id && $0.line == line } ?? false
    } set: {
      if !$0 { state.leaveAsItIs() }
    }
  }

  private var question: String {
    guard let change = state.question?.change else { return "" }
    return """
      \(change.from.title) already becomes \(change.to.title) on this keyboard. Replace that?
      """
  }

  private var hint: String {
    switch state.capture.step {
    case .waiting, .held:
      """
      Press the key. If nothing happens, macOS does not hand it over, and it cannot be changed. \
      Click again to cancel.
      """
    case .notThatOne: "macOS does not hand over that key, so it cannot be changed. Press another."
    case .capsLockIsOn: "Press Caps Lock once more, so that it is off."
    }
  }

  private func field(_ key: Key?, _ side: KeyboardPageState.Field.Side, of line: Key?)
    -> some View
  {
    let field = KeyboardPageState.Field(keyboard: keyboard.id, line: line, side: side)
    let isWaiting = state.field == field
    let title = isWaiting ? "Press a Key…" : key?.title ?? "Choose…"
    return Button {
      if isWaiting { state.stopWaiting() } else { record(field) }
    } label: {
      Text(title).frame(minWidth: 130)
    }
    .accessibilityLabel(side == .from ? "Key that is pressed" : "What it becomes")
    .accessibilityValue(title)
  }

  private func record(_ field: KeyboardPageState.Field) {
    state.wait(for: field) { key, field in
      state.choose(key, for: field, of: keyboard, in: &section)
    }
  }

  @ViewBuilder private var notes: some View {
    let lost = state.lost(by: changes)
    if !lost.atLast.isEmpty {
      Caution("With these changes, no key of this keyboard gives \(names(lost.atLast)).")
    }
    if !lost.untilAllowed.isEmpty {
      Caution(
        """
        Until you allow Input Monitoring, no key of this keyboard gives \
        \(names(lost.untilAllowed)).
        """)
    }
    if state.changesNothing == keyboard.id {
      Caution("That key would become itself, so nothing was changed.")
    }
    if let problem = state.status.problems[keyboard.id] {
      Caution(problem.explanation)
    }
    if state.status.changedByOthers.contains(keyboard.id) {
      Text(
        """
        Another program has changed keys of this keyboard too. Its changes stay, and a field \
        reads such a key as what it has become.
        """
      )
      .font(.callout)
      .foregroundStyle(.secondary)
    }
  }

  private func names(_ keys: [Key]) -> String {
    keys.map { $0.name == "left_command" ? "Command ⌘" : $0.title }
      .formatted(.list(type: .or).locale(Locale(identifier: "en")))
  }
}

/// Only there when a key was chosen that needs it. The user reads what it means
/// before macOS asks.
private struct PermissionSection: View {
  let state: KeyboardPageState
  let settings: KeyboardSettings

  var body: some View {
    let waiting = state.waiting(in: settings)
    if !waiting.isEmpty {
      Section {
        Caution("Waiting: \(names(waiting)). All other changes count without this.")
        Text(
          """
          To change what letters, digits, signs and the number pad do, macOS wants you to allow \
          “Input Monitoring”. It would let an app read every key that you press, in all apps. \
          Input Manager reads none for this: it only tells macOS which key becomes which. You \
          can take the permission back at any time in System Settings, under Privacy & Security.
          """)
        Button(isRefused ? "Open Input Monitoring…" : "Let macOS Ask…") {
          state.allowInputMonitoring()
        }
        .disabled(state.isAsking)
        if state.mayNeedRestart {
          Text(
            """
            Is Input Manager already on in that list? Then quit it and open it again: macOS may \
            not tell an app that runs.
            """
          )
          .foregroundStyle(.secondary)
        }
      } header: {
        Text("Input Monitoring: \(isRefused ? "not allowed" : "not decided yet")")
      }
    } else if !state.restricted(in: settings).isEmpty {
      Section {
        Text(
          """
          Input Monitoring is allowed. If a letter still does what it did, quit Input Manager \
          and open it again.
          """
        )
        .foregroundStyle(.secondary)
      }
    }
  }

  private var isRefused: Bool { state.status.inputMonitoring == .refused }

  private func names(_ keys: [Key]) -> String {
    keys.map(\.title).formatted(.list(type: .and).locale(Locale(identifier: "en")))
  }
}

private struct Caution: View {
  private let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Label(text, systemImage: "exclamationmark.triangle")
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }
}
