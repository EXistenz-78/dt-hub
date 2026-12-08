import Foundation
import HubCore
import HubKit

/// Why a capture stopped, in the words the user gets.
private struct QueueCaptureStop: Error { let text: String }

/// An entry as far as it can be made at once: a guided pipeline's plug-in has still to be asked for its snapshot.
struct QueueDraft {
  var entry: QueueEntry
  let guided: (pluginID: String, name: String, passes: Int)?
}

/// The queue's side of the Generation tab (queue design §5): what an entry saves, how it is put back, and the RUN that
/// is waited for.
extension GenerationController {
  var queueIsRunning: Bool { queueLink?.runner.isRunning ?? false }

  /// RUN as the user asks for it (the button, ⌘↩, an agent): the queue shows it and runs what is added to it after it.
  /// A RUN that cannot be saved as an entry starts all the same, without a row.
  @discardableResult
  func runFromUser() -> Bool {
    guard let link = queueLink else { return run() }
    guard !link.runner.isRunning, canRun() else { return false }
    // Taken before RUN: it writes the seed drawn, and a pipeline may leave the button as it ends.
    let draft = try? draftQueueEntry(store: link.store).get()
    session.dismissFailure()
    let before = session.results.first?.id
    guard run() else {
      if let draft { try? FileManager.default.removeItem(at: link.store.folder(for: draft.entry.id)) }
      return false
    }
    let preparing = preparation
    var snapshot: Task<Void, Never>?
    if let draft, draft.guided != nil {
      // The row is there at once and is completed (or taken away) as soon as the plug-in answers.
      snapshot = Task {
        if let entry = await completeQueueEntry(draft, store: link.store).entry {
          link.store.update(entry)
        } else {
          link.store.remove(id: draft.entry.id)
        }
      }
    }
    link.runner.follow(draft?.entry) { [self] in
      let outcome = await waitForRun(preparing, since: before)
      await snapshot?.value
      return outcome
    }
    return true
  }

  /// The user's +: the tabs as they are go in the queue and, while something runs, take their turn after it. Returns why
  /// they could not, or nil.
  func addToQueue() async -> String? {
    guard let link = queueLink else { return nil }
    // Asked before the capture: a plug-in may take a moment, and the RUN may end meanwhile.
    let reserved = link.runner.reserve()
    let result = await captureQueueEntry(store: link.store)
    if let entry = result.entry {
      link.runner.enqueue(entry, reserved: reserved)
      return nil
    }
    if reserved { link.runner.release() }
    return result.problem
  }

  /// The tabs as they are now, as a queue entry; nil with the reason when they cannot be queued (no model, a guided
  /// pipeline whose plug-in is closed or does not support the queue, a picture that cannot be copied). The entry's
  /// pictures are copied into its folder. Async: a guided pipeline's plug-in is asked for its own snapshot.
  func captureQueueEntry(
    store: QueueStore
  ) async -> (entry: QueueEntry?, problem: String?) {
    switch draftQueueEntry(store: store) {
    case .success(let draft): return await completeQueueEntry(draft, store: store)
    case .failure(let stop): return (nil, stop.text)
    }
  }

  /// What the tabs hold now, taken at once: the user may change them while a plug-in answers.
  private func draftQueueEntry(store: QueueStore) -> Result<QueueDraft, QueueCaptureStop> {
    guard let model = connection.selection.selectedFile else {
      return .failure(QueueCaptureStop(text: String(localized: "queue.error.noModel")))
    }
    let held = contributions?.pipeline
    let id = UUID()
    let folder = store.folder(for: id)
    let preset = Preset(
      name: "", model: model, prompt: prompt, negativePrompt: negativePrompt, parameters: parameters)
    let locked = lockRatio
    let chosenFiles = modelSwap(for: model).swap ?? ModelSwap()
    do {
      var queued: QueuedPipeline?
      var guided: (pluginID: String, name: String, passes: Int)?
      let inputs = try control.captureForQueue(into: folder)
      if let held {
        if held.pipeline.guided != nil {
          guard let pluginID = held.pluginID else { throw QueueCaptureStop(text: String(localized: "queue.error.guidedClosed")) }
          guided = (pluginID, held.pipeline.name, held.pipeline.passCount)
        } else if let name = held.userPipelineName {
          queued = .user(name: name)
        } else if let pluginID = held.pluginID {
          let steps = try store.copyingImages(of: held.pipeline.steps, forEntry: id)
          queued = .plugin(pluginID: pluginID, name: held.pipeline.name, steps: steps)
        }
      }
      let entry = QueueEntry(
        id: id, preset: preset, lockRatio: locked, control: inputs, pipeline: queued, modelSwap: chosenFiles)
      return .success(QueueDraft(entry: entry, guided: guided))
    } catch let stop as QueueCaptureStop {
      try? FileManager.default.removeItem(at: folder)
      return .failure(stop)
    } catch {
      try? FileManager.default.removeItem(at: folder)
      return .failure(
        QueueCaptureStop(text: String(format: String(localized: "queue.error.copy"), error.localizedDescription)))
    }
  }

  private func completeQueueEntry(_ draft: QueueDraft, store: QueueStore) async -> (entry: QueueEntry?, problem: String?) {
    guard let guided = draft.guided else { return (draft.entry, nil) }
    let folder = store.folder(for: draft.entry.id)
    let pluginFolder = folder.appendingPathComponent("plugin", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: pluginFolder, withIntermediateDirectories: true)
    } catch {
      try? FileManager.default.removeItem(at: folder)
      return (nil, String(format: String(localized: "queue.error.copy"), error.localizedDescription))
    }
    let answer = await guidedChannel?.request(
      PluginQueue.captureRequest(folder: pluginFolder), guided.pluginID, PluginRegistry.unbounded)
    switch PluginQueue.parseCapture(answer) {
    case .success(let state):
      var entry = draft.entry
      entry.pipeline = .guided(pluginID: guided.pluginID, name: guided.name, passes: guided.passes, state: state)
      return (entry, nil)
    case .failure(let problem):
      try? FileManager.default.removeItem(at: folder)
      return (nil, Self.queueProblemText(problem, key: "queue.error.guidedRefused"))
    }
  }

  /// The words for a plug-in that cannot take part in the queue. `key` is the catalog entry for an error the plug-in gave.
  private static func queueProblemText(_ problem: PluginQueueProblem, key: String) -> String {
    switch problem {
    case .notLoaded: String(localized: "queue.error.guidedClosed")
    case .unsupported: String(localized: "queue.error.guidedUnsupported")
    case .refused(let text):
      String(format: NSLocalizedString(key, comment: ""), text.isEmpty ? "—" : text)
    }
  }

  /// Puts an entry on the tabs: model, prompt, negative prompt, parameters, Control and the pipeline of RUN. Returns why
  /// it could not be, or nil.
  func restoreQueueEntry(_ entry: QueueEntry, store: QueueStore) async -> String? {
    let model = entry.preset.model
    if !model.isEmpty {
      guard connection.monitor.catalog.model(forFile: model) != nil else {
        return String(format: String(localized: "queue.error.modelMissing"), model)
      }
    }
    do {
      try control.restoreFromQueue(entry.control, from: store.folder(for: entry.id))
    } catch {
      return String(format: String(localized: "queue.error.copy"), String(describing: error))
    }
    if !model.isEmpty { connection.selection.select(model) }
    parameters = entry.preset.parameters
    prompt = entry.preset.prompt
    negativePrompt = entry.preset.negativePrompt
    lockRatio = entry.lockRatio
    switch entry.pipeline {
    case .user(let name):
      if let problem = selectPipeline(named: name) { return problem }
    case .plugin(let pluginID, let name, let steps):
      do {
        let own = try store.copyingImagesForRestore(of: steps)
        contributions?.setPipeline(PluginPipeline(name: name, steps: own), pluginID: pluginID)
      } catch {
        return String(format: String(localized: "queue.error.copy"), error.localizedDescription)
      }
    case .guided(let pluginID, _, _, let state):
      // Nothing else is on RUN, so the plug-in's proposal meets no other (no choice between two plug-ins appears).
      contributions?.removePipeline()
      let request = PluginQueue.prepareRequest(
        folder: store.folder(for: entry.id).appendingPathComponent("plugin", isDirectory: true), state: state,
        model: model, family: family())
      let answer = await guidedChannel?.request(request, pluginID, PluginRegistry.unbounded)
      if let problem = PluginQueue.parsePrepare(answer) {
        return Self.queueProblemText(problem, key: "queue.error.guidedPrepare")
      }
    case nil:
      contributions?.removePipeline()
    }
    return nil
  }

  /// Presses RUN and waits for it to end, a pipeline included.
  func runQueueEntryAndWait() async -> QueueRunOutcome {
    session.dismissFailure()
    let before = session.results.first?.id
    guard run() else { return .failed(String(localized: "queue.error.cannotRun")) }
    return await waitForRun(preparation, since: before)
  }

  /// Returns when the RUN begun with `preparing` is over; `before` is the newest result there was before it.
  private func waitForRun(_ preparing: Task<Void, Never>?, since before: UUID?) async -> QueueRunOutcome {
    // A pipeline is all inside `preparation`; a plain RUN hands over to the session, which is awaited next.
    await preparing?.value
    await session.waitUntilFinished()
    // A plug-in's montage is read and saved away from the main actor: it is in the strip only after this.
    await session.waitForAdoptions()
    // A RUN that failed before it began leaves the mark of the one stopped before it: the failure is read first.
    if case .failed(let error) = session.phase { return .failed(String(describing: error)) }
    if session.lastRunWasStopped { return .stopped }
    if session.results.first?.id == before { return .failed(String(localized: "queue.error.noResult")) }
    return .finished
  }
}

/// The queue's view of the app.
@MainActor
final class AppQueueHost: QueueHost {
  private let generation: GenerationController
  private let store: QueueStore

  init(generation: GenerationController, store: QueueStore) {
    self.generation = generation
    self.store = store
  }

  func canRun() -> Bool { generation.canRun() }
  /// The files of the entry restored last, for its run.
  private var files: (model: String, swap: ModelSwap)?

  func restore(_ entry: QueueEntry) async -> String? {
    files = entry.modelSwap.map { (entry.preset.model, $0) }
    return await generation.restoreQueueEntry(entry, store: store)
  }

  func runAndWait() async -> QueueRunOutcome {
    generation.queuedSwap = files
    defer { generation.queuedSwap = nil }
    return await generation.runQueueEntryAndWait()
  }
  func stop() { generation.stop() }
}
