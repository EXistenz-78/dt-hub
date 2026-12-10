/// One at a time, first come first served: the questions to the model in memory wait their turn here, so nothing asks it
/// while an adapter is attached, and nothing swaps it for another model in the middle of a run.
@MainActor
final class SerialGate {
  private var busy = false
  private var waiting: [CheckedContinuation<Void, Never>] = []

  func enter() async {
    guard busy else {
      busy = true
      return
    }
    await withCheckedContinuation { waiting.append($0) }
  }

  func leave() {
    if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
  }
}
