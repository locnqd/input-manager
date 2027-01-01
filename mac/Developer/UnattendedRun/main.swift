import Actions
import AppKit
import DeveloperKit
import Host
import InputCore
import TrackpadModule

// Plays made-up touches through the whole app, with real keys, while nobody is
// there. `docs/dev/how-to/run-unattended.md` says how to use it.

let mode = CommandLine.arguments.dropFirst().first ?? ""
guard ["guard", "live", "live-with-clipboard"].contains(mode), CommandLine.arguments.count == 3
else {
  print("usage: unattended-run guard|live|live-with-clipboard TOUCHES.jsonl")
  exit(1)
}

let ending = Ending()

/// Whatever happens, the run is over then.
let mostTime = DispatchTimeInterval.seconds(100)
let timeToEnd = DispatchTimeInterval.seconds(10)
DispatchQueue.global().asyncAfter(deadline: .now() + mostTime) {
  print("RESULT: failed, it took too long")
  DispatchQueue.global().asyncAfter(deadline: .now() + timeToEnd) { exit(3) }
  ending.run()
  exit(3)
}
setvbuf(stdout, nil, _IOLBF, 0)

Task {
  do {
    let recording = try Recording(Data(contentsOf: URL(filePath: CommandLine.arguments[2])))
    let problem =
      mode == "guard"
      ? await UnattendedRun.testGuard(recording, ending)
      : try await UnattendedRun.live(
        recording, ending, withClipboard: mode == "live-with-clipboard")
    ending.run()
    print("RESULT: \(problem.map { "failed, \($0)" } ?? "passed")")
    exit(problem == nil ? 0 : 2)
  } catch {
    ending.run()
    print("RESULT: failed, \(error)")
    exit(1)
  }
}
// macOS refuses to say where the focus is on the whole screen until this process
// is an app. Without a Dock icon it does not come to the front.
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.finishLaunching()
// macOS only tells which app is in front while the main thread listens.
RunLoop.main.run()
