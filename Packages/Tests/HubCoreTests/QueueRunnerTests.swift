import Foundation
import HubKit
import Testing

@testable import HubCore

@MainActor
final class FakeQueueHost: QueueHost {
  var allowed = true
  /// What `restore` answers per prompt (nil = ok).
  var restoreProblems: [String: String] = [:]
  /// What `runAndWait` answers, in order.
  var outcomes: [QueueRunOutcome] = []
  private(set) var restored: [String] = []
  private(set) var runs = 0
  private(set) var stops = 0
  /// Runs while an entry is being restored (a test presses Stop here).
  var onRestore: (@MainActor () -> Void)?
  /// A restore that waits for a plug-in that never answers: it ends only when its task is cancelled.
  var hangsInRestore = false

  func canRun() -> Bool { allowed }
  func restore(_ entry: QueueEntry) async -> String? {
    restored.append(entry.preset.prompt)
    onRestore?()
    if hangsInRestore {
      try? await Task.sleep(for: .seconds(30))
      if Task.isCancelled { return "cancelled" }
    }
    return restoreProblems[entry.preset.prompt]
  }
  func runAndWait() async -> QueueRunOutcome {
    runs += 1
    return outcomes.isEmpty ? .finished : outcomes.removeFirst()
  }
  func stop() { stops += 1 }
}

@MainActor
struct QueueRunnerTests {
  func make(_ prompts: [String], host: FakeQueueHost = FakeQueueHost()) -> (QueueStore, QueueRunner, FakeQueueHost) {
    let store = QueueStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("QR-\(UUID())"))
    for prompt in prompts { store.add(QueueEntry(preset: Preset(name: "", prompt: prompt))) }
    return (store, QueueRunner(store: store, host: host), host)
  }

  func statuses(_ store: QueueStore) -> [QueueStatus] { store.entries.map(\.status) }

  @Test func runsAllPendingInOrder() async {
    let (store, runner, host) = make(["a", "b", "c"])
    await runner.run()
    #expect(store.entries.isEmpty, "finished entries leave the list")
    #expect(host.restored == ["a", "b", "c"])
    #expect(runner.state == .idle)
  }

  @Test func aFailedEntryGetsFailedAndTheQueueContinues() async {
    let host = FakeQueueHost()
    host.outcomes = [.finished, .failed("boom"), .finished]
    let (store, runner, _) = make(["a", "b", "c"], host: host)
    await runner.run()
    #expect(statuses(store) == [.failed("boom")])
  }

  @Test func anEntryThatCannotBeRestoredIsFailedAndSkipped() async {
    let host = FakeQueueHost()
    host.restoreProblems["b"] = "modello assente"
    let (store, runner, _) = make(["a", "b", "c"], host: host)
    await runner.run()
    #expect(statuses(store) == [.failed("modello assente")])
    #expect(host.runs == 2)
  }

  @Test func stopLeavesTheCurrentEntryPendingAndStops() async {
    let host = FakeQueueHost()
    host.outcomes = [.finished, .stopped]
    let (store, runner, _) = make(["a", "b", "c"], host: host)
    await runner.run()
    #expect(statuses(store) == [.pending, .pending])
    #expect(runner.state == .idle)
  }

  @Test func emptyQueueSetsAMessage() async {
    let (_, runner, host) = make([])
    await runner.run()
    #expect(runner.message != nil)
    #expect(host.runs == 0)
  }

  @Test func cannotRunDoesNotStart() async {
    let host = FakeQueueHost()
    host.allowed = false
    let (store, runner, _) = make(["a"], host: host)
    await runner.run()
    #expect(runner.message != nil)
    #expect(statuses(store) == [.pending])
    #expect(host.restored.isEmpty)
  }

  @Test func finishedEntriesAreNotRunAgain() async {
    let (store, runner, host) = make(["a", "b"])
    store.setStatus(.done, for: store.entries[0].id)
    await runner.run()
    #expect(host.restored == ["b"])
  }

  @Test func stopDuringRestoreLeavesTheEntryPendingAndRunsNothing() async {
    let (store, runner, host) = make(["a", "b"])
    host.onRestore = { runner.stop() }
    await runner.run()
    #expect(statuses(store) == [.pending, .pending])
    #expect(host.runs == 0)
    #expect(runner.state == .idle)
  }

  @Test func stopEndsARestoreThatNeverAnswers() async {
    let host = FakeQueueHost()
    host.hangsInRestore = true
    let (store, runner, _) = make(["a", "b"], host: host)
    let begun = ContinuousClock.now
    runner.start()
    while host.restored.isEmpty { await Task.yield() }
    runner.stop()
    while runner.isRunning, ContinuousClock.now - begun < .seconds(5) { try? await Task.sleep(for: .milliseconds(10)) }
    #expect(!runner.isRunning, "Stop must not wait for the plug-in")
    #expect(statuses(store) == [.pending, .pending], "a cancelled restore is not a failure of the entry")
    #expect(host.runs == 0)
  }

  @Test func stopAsksTheHostToStop() {
    let (_, runner, host) = make(["a"])
    runner.stop()
    #expect(host.stops == 1)
  }

  // MARK: Following a RUN

  func entry(_ prompt: String, status: QueueStatus = .pending) -> QueueEntry {
    QueueEntry(status: status, preset: Preset(name: "", prompt: prompt))
  }

  func prompts(_ store: QueueStore) -> [String] { store.entries.map(\.preset.prompt) }

  /// A RUN that ends when the test says so.
  @MainActor
  final class PressedRun {
    private var waiting: CheckedContinuation<QueueRunOutcome, Never>?
    private var early: QueueRunOutcome?
    func outcome() async -> QueueRunOutcome {
      if let early { return early }
      return await withCheckedContinuation { waiting = $0 }
    }
    func end(_ outcome: QueueRunOutcome) {
      if let waiting { waiting.resume(returning: outcome) } else { early = outcome }
      waiting = nil
    }
  }

  func wait(for runner: QueueRunner) async {
    let begun = ContinuousClock.now
    while runner.isRunning, ContinuousClock.now - begun < .seconds(5) { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(!runner.isRunning)
  }

  @Test func aPressedRunIsShownAtTheTopAndLeavesWhenItFinishes() async {
    let (store, runner, host) = make(["old"])
    let run = PressedRun()
    runner.follow(entry("now")) { await run.outcome() }
    #expect(runner.isRunning)
    #expect(!runner.runsAllPending)
    #expect(prompts(store) == ["now", "old"])
    #expect(statuses(store) == [.running, .pending])
    run.end(.finished)
    await wait(for: runner)
    #expect(prompts(store) == ["old"])
    #expect(host.restored.isEmpty, "an entry that was already waiting does not start by itself")
  }

  @Test func whatIsAddedDuringARunStartsAfterIt() async {
    let (store, runner, host) = make(["old"])
    let run = PressedRun()
    runner.follow(entry("now")) { await run.outcome() }
    runner.enqueue(entry("b"))
    runner.enqueue(entry("c"))
    #expect(prompts(store) == ["now", "b", "c", "old"])
    run.end(.finished)
    await wait(for: runner)
    #expect(host.restored == ["b", "c"])
    #expect(prompts(store) == ["old"])
  }

  @Test func aFailedRunStaysMarkedAndTheNextOnesStillRun() async {
    let (store, runner, host) = make([])
    let run = PressedRun()
    runner.follow(entry("now")) { await run.outcome() }
    runner.enqueue(entry("b"))
    run.end(.failed("boom"))
    await wait(for: runner)
    #expect(host.restored == ["b"])
    #expect(statuses(store) == [.failed("boom")])
  }

  @Test func aStoppedRunStaysWaitingWithWhatWasAdded() async {
    let (store, runner, host) = make([])
    let run = PressedRun()
    runner.follow(entry("now")) { await run.outcome() }
    runner.enqueue(entry("b"))
    run.end(.stopped)
    await wait(for: runner)
    #expect(host.restored.isEmpty)
    #expect(statuses(store) == [.pending, .pending])
  }

  /// Stop pressed while the RUN is still being prepared: it makes no picture, which reads as a failure.
  @Test func stopNotedByTheAppKeepsTheRunWaitingWhateverItReports() async {
    let (store, runner, host) = make([])
    let run = PressedRun()
    runner.follow(entry("now")) { await run.outcome() }
    runner.enqueue(entry("b"))
    runner.noteStop()
    #expect(runner.state == .stopping)
    #expect(host.stops == 0, "the app has already stopped")
    run.end(.failed("no result"))
    await wait(for: runner)
    #expect(statuses(store) == [.pending, .pending])
  }

  @Test func aRunThatCannotBeSavedHasNoRowButStillLeadsTheOthers() async {
    let (store, runner, host) = make([])
    let run = PressedRun()
    runner.follow(nil) { await run.outcome() }
    runner.enqueue(entry("b"))
    run.end(.finished)
    await wait(for: runner)
    #expect(host.restored == ["b"])
    #expect(store.entries.isEmpty)
  }

  /// The + of a guided pipeline asks its plug-in first: the RUN may end before the answer.
  @Test func anEntryReservedBeforeTheEndStillRuns() async {
    let (store, runner, host) = make([])
    let run = PressedRun()
    runner.follow(entry("now")) { await run.outcome() }
    #expect(runner.reserve())
    run.end(.finished)
    try? await Task.sleep(for: .milliseconds(50))
    #expect(runner.isRunning)
    runner.enqueue(entry("late"), reserved: true)
    await wait(for: runner)
    #expect(host.restored == ["late"])
    #expect(store.entries.isEmpty)
  }

  @Test func aReservationGivenBackLetsTheQueueEnd() async {
    let (_, runner, _) = make([])
    let run = PressedRun()
    runner.follow(nil) { await run.outcome() }
    #expect(runner.reserve())
    run.end(.finished)
    runner.release()
    await wait(for: runner)
  }

  @Test func withNothingRunningAnAddedEntryOnlyWaits() {
    let (store, runner, host) = make(["old"])
    #expect(!runner.reserve())
    runner.enqueue(entry("b"))
    #expect(prompts(store) == ["old", "b"])
    #expect(!runner.isRunning)
    #expect(host.restored.isEmpty)
  }

  @Test func anEntryAddedWhileStartRunsIsRunToo() async {
    let host = FakeQueueHost()
    let (store, runner, _) = make(["a"], host: host)
    host.onRestore = { [unowned host] in
      host.onRestore = nil
      #expect(runner.runsAllPending)
      runner.enqueue(QueueEntry(preset: Preset(name: "", prompt: "b")))
    }
    await runner.run()
    #expect(host.restored == ["a", "b"])
    #expect(store.entries.isEmpty)
  }
}
