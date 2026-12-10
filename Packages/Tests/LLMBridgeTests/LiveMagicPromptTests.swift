import Foundation
import HubKit
import MLX
import MLXLMCommon
import MLXNN
import MLXVLM
import Testing

@testable import LLMBridge

/// Needs Qwen3-VL-8B with Ideogram's `magic_prompt_lora/` inside: run with
/// `TEST_RUNNER_DTHUB_LIVE_MAGIC_PROMPT=/path/to/model-folder xcodebuild test -scheme DTHubPackages-Package -destination 'platform=macOS' -only-testing:LLMBridgeTests/LiveMagicPromptTests`
@Suite(.serialized)
struct LiveMagicPromptTests {
  static let modelPath = ProcessInfo.processInfo.environment["DTHUB_LIVE_MAGIC_PROMPT"]

  var folder: URL { URL(fileURLWithPath: Self.modelPath!, isDirectory: true) }
  var adapter: URL { folder.appendingPathComponent("magic_prompt_lora", isDirectory: true) }
  let control = "Describe a lighthouse at night in two sentences."
  let controlOptions = LanguageModelOptions(temperature: 0, maxTokens: 80)

  func loaded() async throws -> MLXLanguageModelService {
    let service = MLXLanguageModelService()
    try await service.load(.init(path: folder.path, name: "qwen", sizeBytes: 0, supportsImages: true))
    return service
  }

  func requests() throws -> (first: AdapterRequest, then: @Sendable (String) -> AdapterRequest?) {
    let data = try Data(contentsOf: adapter.appendingPathComponent("system_prompts.json"))
    let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: [String: String]])
    let brief = try #require(json["text_to_image_brief"]?["text"])
    let caption = try #require(json["text_to_image_caption"]?["text"])
    @Sendable func request(_ system: String, _ text: String) -> AdapterRequest {
      AdapterRequest(
        prompt: "Aspect ratio: 1:1\nPrompt: \(text)",
        options: LanguageModelOptions(system: system, temperature: 0.7, topP: 0.8, topK: 20, maxTokens: 4096))
    }
    return (
      request(brief, "a golden retriever on a skateboard"),
      { answer in
        let object = (try? JSONSerialization.jsonObject(with: Data(answer.utf8))) as? [String: Any]
        return (object?["prompt"] as? String).map { request(caption, $0) }
      }
    )
  }

  @Test(.enabled(if: modelPath != nil))
  func everyLayerOfTheAdapterFindsItsPlace() async throws {
    let container = try await VLMModelFactory.shared.loadContainer(from: folder, using: TransformersTokenizerLoader())
    let adapter = adapter
    let count = try await container.perform { context in
      let model = try #require(context.model as? Module)
      let count = try LoRAAttachment.attach(folder: adapter, to: model)
      LoRAAttachment.detach(from: model)
      #expect(!model.namedModules().contains { $0.1 is LoRALayer })
      return count
    }
    #expect(count == 368)
  }

  @Test(.enabled(if: modelPath != nil))
  func writesACaptionAndLeavesTheModelAsItWas() async throws {
    let service = try await loaded()
    let before = try await service.respond(to: control, images: [], options: controlOptions)
    let requests = try requests()
    let start = Date()
    let answer = try await service.respond(adapter: adapter, first: requests.first, then: requests.then)
    print("LIVE magic prompt (\(Int(Date().timeIntervalSince(start))) s): \(answer ?? "nil")")
    #expect(answer?.contains("compositional_deconstruction") == true)
    #expect(try await service.respond(to: control, images: [], options: controlOptions) == before)
  }

  @Test(.enabled(if: modelPath != nil))
  func anAdapterForAnotherModelIsRefusedAndTheModelStillAnswers() async throws {
    let other = FileManager.default.temporaryDirectory.appendingPathComponent("wrong-lora-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    try #"{"r":2,"lora_alpha":2}"#.write(
      to: other.appendingPathComponent("adapter_config.json"), atomically: true, encoding: .utf8)
    let stem = "base_model.model.model.language_model.layers.0.self_attn.q_proj"
    try MLX.save(
      arrays: ["\(stem).lora_A.weight": MLXArray.zeros([2, 7]), "\(stem).lora_B.weight": MLXArray.zeros([7, 2])],
      url: other.appendingPathComponent("adapter_model.safetensors"))
    let service = try await loaded()
    let before = try await service.respond(to: control, images: [], options: controlOptions)
    let requests = try requests()
    await #expect(throws: LanguageModelError.self) {
      try await service.respond(adapter: other, first: requests.first, then: requests.then)
    }
    #expect(try await service.respond(to: control, images: [], options: controlOptions) == before)
  }

  @Test(.enabled(if: modelPath != nil))
  func freeingTheMemoryStopsBeforeTheSecondQuestion() async throws {
    let service = try await loaded()
    let requests = try requests()
    let adapter = adapter
    let run = Task {
      try await service.respond(
        adapter: adapter, first: requests.first,
        then: { _ in
          Issue.record("the second question was prepared after unload")
          return nil
        })
    }
    try await Task.sleep(for: .seconds(3))
    await service.unload()
    await #expect(throws: LanguageModelError.interrupted) { try await run.value }
  }
}
