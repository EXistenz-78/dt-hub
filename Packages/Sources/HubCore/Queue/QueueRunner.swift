import Foundation
import HubKit
import Observation

/// How the RUN of a queue entry ended.
public enum QueueRunOutcome: Equatable, Sendable {
  case finished
  case failed(String)
  /// The user pressed Stop.
  case stopped
}

/// What the queue needs from the app: put an entry on the tabs, run it, stop.
@MainActor
public protocol QueueHost: AnyObject {
  /// True when server, model and session allow a RUN.
  func canRun() -> Bool
  /// Puts the entry on Generation and Control; nil when done, otherwise why it could not be.
  func restore(_ entry: QueueEntry) async -> String?
  /// Presses RUN and returns when it, pipeline included, is over.
  func runAndWait() async -> QueueRunOutcome
  func stop()
}

/// Runs the entries of a `QueueStore` one after the other (queue design §3, and 2026-12-08). Two ways to begin: Start
/// runs every pending entry; a RUN pressed by the user is *followed*, and then only what was added during it runs. A
/// finished entry leaves the list, a failed one stays marked and the queue goes on, Stop ends everything and the entry
/// that was running stays pending.
@MainActor
@Observable
public final class QueueRunner {
  public enum State: Equatable, Sendable {
    case idle
    /// The entry under way; nil for a followed RUN that could not be saved as an entry.
    case running(UUID?)
    case stopping
  }

  public enum Message: Equatable, Sendable {
    case noPending
    case cannotRun
  }

  public private(set) var state: State = .idle
  /// Something to tell the user after Start (nothing to run, or a RUN not possible now).
  public private(set) var message: Message?
  /// True while Start runs the queue: every pending entry will run, also one added meanwhile.
  public private(set) var runsAllPending = false

  @ObservationIgnored private let store: QueueStore
  @ObservationIgnored private let host: any QueueHost
  @ObservationIgnored private var stopRequested = false
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var restoreTask: Task<String?, Never>?
  /// The entries added while this was running, waiting their turn.
  @ObservationIgnored private var chain: Set<UUID> = []
  /// Entries announced but not here yet (a plug-in is being asked for its snapshot): the queue waits for them.
  @ObservationIgnored private var reserved = 0

  public init(store: QueueStore, host: any QueueHost) {
    self.store = store
    self.host = host
  }

  public var isRunning: Bool { state != .idle }

  /// Starts the loop in the background; ignored while it runs.
  public func start() {
    guard !isRunning else { return }
    task = Task { await run() }
  }

  /// Stops the RUN in progress and the queue.
  public func stop() {
    stopRequested = true
    noteStop()
    host.stop()
  }

  /// The app stopped its RUN by itself (Stop in the header, ⌘.): the queue ends with it.
  public func noteStop() {
    guard isRunning else { return }
    stopRequested = true
    state = .stopping
    restoreTask?.cancel()
  }

  /// The loop itself; `start()` runs it in a task.
  public func run() async {
    guard !isRunning else { return }
    message = nil
    stopRequested = false
    guard store.firstPending != nil else {
      message = .noPending
      return
    }
    guard host.canRun() else {
      message = .cannotRun
      return
    }
    chain = []
    reserved = 0
    runsAllPending = true
    await drain()
  }

  /// A RUN the user has just pressed: its entry (nil when it could not be saved) is shown at the top while it runs, and
  /// what is added meanwhile runs after it. `finished` returns when the RUN is over.
  public func follow(_ entry: QueueEntry?, finished: @escaping @MainActor () async -> QueueRunOutcome) {
    guard !isRunning else { return }
    message = nil
    stopRequested = false
    chain = []
    reserved = 0
    runsAllPending = false
    let id = entry?.id
    if var entry {
      entry.status = .running
      store.insert(entry, at: 0)
    }
    state = .running(id)
    task = Task {
      let outcome = await finished()
      settle(id, outcome)
      await drain()
    }
  }

  /// Before an entry that takes a moment to make: true when something is running and will wait for it.
  public func reserve() -> Bool {
    guard isRunning, !stopRequested else { return false }
    reserved += 1
    return true
  }

  /// A reserved entry that will not come after all.
  public func release() {
    reserved = max(0, reserved - 1)
  }

  /// The user's +: the entry goes in the list and, while something runs, takes its turn after it.
  public func enqueue(_ entry: QueueEntry, reserved wasReserved: Bool = false) {
    if wasReserved { release() }
    guard isRunning, !stopRequested, !runsAllPending else {
      store.add(entry)
      return
    }
    // Above the entries that wait for Start: after the one running and those already added to it.
    let last = store.entries.lastIndex { $0.status == .running || chain.contains($0.id) }
    chain.insert(entry.id)
    store.insert(entry, at: last.map { $0 + 1 } ?? 0)
  }

  // MARK: Private

  private var next: QueueEntry? {
    runsAllPending ? store.firstPending : store.entries.first { chain.contains($0.id) && $0.status == .pending }
  }

  /// Marks how the RUN of an entry ended. A Stop noted meanwhile counts whatever the RUN reports: one stopped while it
  /// was being prepared reads as a failure.
  private func settle(_ id: UUID?, _ outcome: QueueRunOutcome) {
    let outcome = stopRequested ? .stopped : outcome
    if outcome == .stopped { stopRequested = true }
    guard let id else { return }
    switch outcome {
    case .finished: store.remove(id: id)
    case .failed(let reason): store.setStatus(.failed(reason), for: id)
    case .stopped: store.setStatus(.pending, for: id)
    }
  }

  private func drain() async {
    while !stopRequested {
      guard let entry = next else {
        if reserved == 0 { break }
        try? await Task.sleep(for: .milliseconds(20))
        continue
      }
      chain.remove(entry.id)
      state = .running(entry.id)
      store.setStatus(.running, for: entry.id)
      // The restore runs in a task of its own so that Stop can end it: a plug-in that never answers must not hold the queue.
      let restoring = Task { await host.restore(entry) }
      restoreTask = restoring
      let problem = await restoring.value
      restoreTask = nil
      // Stop was pressed while the entry was being put on the tabs: whatever the restore said, nothing runs and the entry waits.
      if stopRequested {
        store.setStatus(.pending, for: entry.id)
        break
      }
      if let problem {
        store.setStatus(.failed(problem), for: entry.id)
        continue
      }
      settle(entry.id, await host.runAndWait())
    }
    chain = []
    reserved = 0
    runsAllPending = false
    state = .idle
  }
}
