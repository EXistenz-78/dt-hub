import Foundation
import HubKit
import Testing

@testable import HubCore

/// A source that does not know about adapters (LM Studio's server).
private actor PlainService: LanguageModelService {
  func load(_ model: LanguageModelDescriptor) async throws {}
  func unload() async {}
  func respond(to prompt: String, images: [URL], options: LanguageModelOptions, history: [LanguageModelTurn]) async throws
    -> String
  { "plain" }
}

@MainActor
struct LanguageModelAdapterTests {
  let tests = LanguageModelManagerTests()
  let adapter = URL(fileURLWithPath: "/m/lora")
  let first = AdapterRequest(prompt: "first", options: LanguageModelOptions())

  func model(_ name: String, _ manager: LanguageModelManager) throws -> LanguageModelDescriptor {
    try #require(manager.availableModels().first { $0.name == name })
  }

  /// Starts a run with an adapter and returns once its first question is out.
  func startRun(_ manager: LanguageModelManager, _ service: FakeLanguageModelService) async throws -> Task<String?, any Error> {
    let vision = try model("vision-model", manager)
    let adapter = adapter
    let first = first
    let run = Task { @MainActor () -> String? in
      try await manager.respond(
        adapter: adapter, first: first, then: { AdapterRequest(prompt: "after " + $0, options: LanguageModelOptions()) },
        model: vision)
    }
    for _ in 0..<200 where await service.adapterRuns.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    return run
  }

  @Test func loadsTheModelAndAsksBothQuestions() async throws {
    let service = FakeLanguageModelService()
    let manager = tests.manager(service, root: try tests.folder())
    let run = try await startRun(manager, service)
    #expect(try await run.value == "two")
    #expect(await service.loads == ["vision-model"])
    #expect(await service.adapterRuns.first?.0 == adapter)
    #expect(await service.adapterRuns.first?.1 == ["first", "after one"])
  }

  @Test func givingUpAfterTheFirstAnswerIsNil() async throws {
    let service = FakeLanguageModelService()
    let manager = tests.manager(service, root: try tests.folder())
    let vision = try model("vision-model", manager)
    let answer = try await manager.respond(adapter: adapter, first: first, then: { _ in nil }, model: vision)
    #expect(answer == nil)
    #expect(await service.adapterRuns.first?.1 == ["first"])
  }

  @Test func otherQuestionsWaitForTheAdapterToFinish() async throws {
    let service = FakeLanguageModelService()
    let gate = Gate()
    await service.holdAdapter(until: gate)
    let manager = tests.manager(service, root: try tests.folder())
    let run = try await startRun(manager, service)
    let text = try model("text-model", manager)
    let plugin = Task { @MainActor in try await manager.respond(to: "plugin", model: text) }
    let second = Task { @MainActor in try await manager.respond(to: "second plugin", model: text) }
    try await Task.sleep(for: .milliseconds(50))
    #expect(await service.questions.isEmpty)
    #expect(await service.loads == ["vision-model"])
    await gate.open()
    #expect(try await run.value == "two")
    // Both wait their turn; the change of model by the first is not an interruption for the second.
    #expect(try await plugin.value == "an answer")
    #expect(try await second.value == "an answer")
    #expect(await service.loads == ["vision-model", "text-model"])
  }

  @Test func aWaitingQuestionGivesUpWhenTheMemoryIsAskedBack() async throws {
    let service = FakeLanguageModelService()
    let gate = Gate()
    await service.holdAdapter(until: gate)
    let manager = tests.manager(service, root: try tests.folder())
    let run = try await startRun(manager, service)
    let text = try model("text-model", manager)
    let plugin = Task { @MainActor in try await manager.respond(to: "plugin", model: text) }
    try await Task.sleep(for: .milliseconds(50))
    await manager.unload()
    await gate.open()
    _ = try? await run.value
    await #expect(throws: LanguageModelError.interrupted) { try await plugin.value }
    #expect(await service.loads == ["vision-model"])
  }

  @Test func aSourceWithoutAdaptersSaysSo() async throws {
    let service = PlainService()
    await #expect(throws: LanguageModelError.loadFailed("This source cannot attach a LoRA.")) {
      try await service.respond(adapter: adapter, first: first, then: { _ in nil })
    }
  }
}
