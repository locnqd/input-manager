import Actions
import AppKit
import DeveloperKit
import Host
import InputCore
import TrackpadModule

// Plays made-up touches and scrolling through the whole app, with real keys and
// real scroll events, while nobody is there.
// `docs/dev/how-to/run-unattended.md` says how to use it.

let arguments = Array(CommandLine.arguments.dropFirst())
let mode = arguments.first ?? ""
if arguments == [HoldingChild.mode] {
  setvbuf(stdout, nil, _IOLBF, 0)
  HoldingChild.run()
}
let ending = Ending()
let runs: [String: () async throws -> String?] = [
  "guard": { await UnattendedRun.testGuard(try touches(), ending) },
  "live": { try await UnattendedRun.live(try touches(), ending, withClipboard: false) },
  "live-with-clipboard": {
    try await UnattendedRun.live(try touches(), ending, withClipboard: true)
  },
  "guard-scrolling": { LiveScrolling.testGuard() },
  "live-scrolling": { try await LiveScrolling.live(ending) },
]
guard let run = runs[mode], arguments.count == (mode.hasSuffix("scrolling") ? 1 : 2) else {
  print("usage: unattended-run guard|live|live-with-clipboard TOUCHES.jsonl")
  print("       unattended-run guard-scrolling|live-scrolling")
  exit(1)
}

func touches() throws -> Recording {
  try Recording(Data(contentsOf: URL(filePath: arguments[1])))
}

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
    let problem = try await run()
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
// is an app. It stays in the background all the same, because it opens no window
// and never activates itself.
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.finishLaunching()
// macOS only tells which app is in front while the main thread listens.
RunLoop.main.run()
