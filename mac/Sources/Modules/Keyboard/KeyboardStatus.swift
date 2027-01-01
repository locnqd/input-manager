import Host
import InputCore

/// How the keyboards are doing, for the page and the panel.
struct KeyboardStatus: Equatable, Sendable {
  struct Keyboard: Equatable, Identifiable, Sendable {
    var id: String
    var name: String
  }

  var connected: [Keyboard] = []
  /// macOS says which keyboards there are.
  var isListed = true
  var inputMonitoring = InputMonitoring.notDecided
  /// By keyboard.
  var problems: [String: KeyboardProblem] = [:]
  var changedByOthers: Set<String> = []

  /// The parts of one keyboard, and two of the same model, are one.
  mutating func add(_ id: String, named name: String?) {
    guard !connected.contains(where: { $0.id == id }) else { return }
    let name = id == KeyboardID.builtIn ? "Built-in Keyboard" : name ?? "Keyboard \(id)"
    connected.append(Keyboard(id: id, name: name))
  }

  /// For the panel: what matters most, in one line.
  func problem(wanted: [String: [KeyChange]]) -> ModuleProblem? {
    guard isListed else { return ModuleProblem("macOS does not say which keyboards there are") }
    let affected = connected.filter { wanted[$0.id]?.isEmpty == false }
    for keyboard in affected {
      if let problem = problems[keyboard.id] {
        return ModuleProblem("\(keyboard.name): \(problem.inShort)")
      }
    }
    let waiting = affected.flatMap { wanted[$0.id] ?? [] }.filter(\.from.isRestricted).count
    guard inputMonitoring != .allowed, waiting > 0 else { return nil }
    return ModuleProblem(
      "\(waiting == 1 ? "1 key needs" : "\(waiting) keys need") Input Monitoring",
      isSolvedOnPage: true)
  }
}

extension ModuleProblem {
  /// After switching off.
  static let keysAreNotBack = ModuleProblem("macOS has not given the changed keys back yet")
}

/// Why the changes of a keyboard do not count.
enum KeyboardProblem: Error, Equatable {
  case refused
  /// It changed a restricted key, or wrote something that nobody else knows.
  case waitsForAnotherProgram
  /// Without the note, nobody could take the changes back after a crash.
  case cannotNote(String)
  case noPlan

  /// After the name of the keyboard.
  var inShort: String {
    switch self {
    case .refused: "macOS refused the changes"
    case .waitsForAnotherProgram: "another program is in the way"
    case .cannotNote: "the changes cannot be noted down"
    case .noPlan: "the changes cannot be worked out"
    }
  }

  var explanation: String {
    switch self {
    case .refused:
      "macOS refused the changes of this keyboard. Unplug it and plug it in again."
    case .waitsForAnotherProgram:
      """
      Another program has changed keys of this keyboard in a way that Input Manager cannot keep \
      without Input Monitoring, or does not understand. So its changes stay as they are, and \
      yours wait.
      """
    case .cannotNote(let reason):
      """
      Input Manager cannot note down what it changes: \(reason) So it changes nothing new, as \
      it could not give the keys back after a crash.
      """
    case .noPlan: "Input Manager met a fault of its own, so the keys stay as they are."
    }
  }

  var forLog: String {
    if case .cannotNote(let reason) = self { "\(inShort): \(reason)" } else { inShort }
  }
}

extension InputMonitoring {
  var forLog: String {
    switch self {
    case .allowed: "allowed"
    case .refused: "not allowed"
    case .notDecided: "not decided yet"
    }
  }
}
