import DeveloperKit
import Foundation
import Host
import InputCore
import Synchronization

// Lists the actions that a recording leads to, as the Rust tool `list-actions`
// does, but sends the touches through the Host. Both lists have to be the same.

/// What the Host wanted to run. Nothing here touches the Mac.
final class Wanted: Sendable {
  private let actions = Mutex<[String]>([])
  func add(_ action: String) { actions.withLock { $0.append(action) } }
  func takeAll() -> [String] {
    actions.withLock { all in
      defer { all = [] }
      return all
    }
  }
}

func listActions(of recording: Recording, settings: Settings) async -> String {
  // Long before the first touch: the Host leaves out fingers that are down
  // when a module starts.
  let clock = ManualClock(startingAtMs: -1_000_000)
  let player = PlayedTouches.Player()
  let wanted = Wanted()
  let host = Host(
    clock: clock,
    makeCore: { try GestureCore(settings: settings) },
    runAction: { action, gesture, _ in wanted.add("\(gesture) -> \(action.name ?? "unknown")") })
  await host.register(PlayedTouches(player: player))
  await host.setEnabled(true)

  // An action belongs to the prompt of the last frame before it.
  var actions: [Recording.Prompt: [String]] = [:]
  var shown: Recording.Prompt?
  func collect() {
    if let shown { actions[shown, default: []] += wanted.takeAll() }
  }
  for frame in recording.frames {
    clock.advance(toMs: frame.touch.atMs)
    collect()
    player.touch(frame.touch)
    // Waits for the Host if it was called. Unlike `settle`, it leaves the reports
    // that wait for the next one where they are, as in the app.
    await host.setEnabled(true)
    shown = frame.prompt
    collect()
  }
  clock.advance(toMs: .infinity)
  collect()
  if !player.isOpen { print("the Host switched the module off") }

  return recording.prompts.map { prompt, kind in
    let own = actions[prompt] ?? []
    let number = (prompt.number < 10 ? "0" : "") + "\(prompt.number).\(prompt.attempt)"
    let redone = recording.redone.contains(prompt) ? " [redone]" : ""
    let result = own.isEmpty ? "nothing" : own.joined(separator: "; ")
    return "\(number) \(kind)\(redone) | \(result)\n"
  }.joined()
}

let arguments = CommandLine.arguments.dropFirst().map { URL(filePath: $0) }
guard (1...2).contains(arguments.count) else {
  FileHandle.standardError.write(
    Data("usage: list-actions-through-host RECORDING.jsonl [SETTINGS]\n".utf8))
  exit(1)
}
do {
  let recording = try Recording(Data(contentsOf: arguments[0]))
  let settings =
    arguments.count == 2
    ? try SettingsFile.read(Data(contentsOf: arguments[1])) : GestureCore.defaultSettings
  print(await listActions(of: recording, settings: settings), terminator: "")
} catch {
  FileHandle.standardError.write(Data("\(error)\n".utf8))
  exit(1)
}
