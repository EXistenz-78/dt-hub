import Foundation
import HubKit
import Testing

@testable import HubCore

@MainActor
struct PromptAssistantMagicTests {
  final class Log {
    var adapter: URL?
    var requests: [AdapterRequest] = []
    var plain = 0
    var brief = #"{"aspect_ratio":"7:4","prompt":"a cat"}"#
    var caption =
      #"{"aspect_ratio":"7:4","high_level_description":"h","compositional_deconstruction":{"background":"b","elements":[{"type":"obj","desc":"d"}]}}"#
    var error: LanguageModelError?
  }

  /// What lands in the prompt field: the caption laid out to be read.
  static let cleaned = """
    {
      "high_level_description": "h",
      "compositional_deconstruction": {
        "background": "b",
        "elements": [
          {
            "type": "obj",
            "desc": "d"
          }
        ]
      }
    }
    """
  static let magic = LanguageModelProfile(
    magicPrompt: .init(adapter: URL(fileURLWithPath: "/m/qwen/magic_prompt_lora"), briefSystem: "BRIEF", captionSystem: "CAPTION"))
  let model = LanguageModelDescriptor(path: "/m/qwen", name: "qwen", sizeBytes: 1, supportsImages: true)
  let log = Log()

  func assistant(_ profile: LanguageModelProfile = magic) -> PromptAssistant {
    let model = model
    let log = log
    return PromptAssistant(
      resolve: { _, _, _ in .success(.init(model: model, profile: profile)) },
      respond: { _, _, _, _ throws(LanguageModelError) in
        log.plain += 1
        return "plain"
      },
      respondWithAdapter: { adapter, first, next, _ throws(LanguageModelError) in
        if let error = log.error { throw error }
        log.adapter = adapter
        log.requests = [first]
        guard let second = next(log.brief) else { return nil }
        log.requests.append(second)
        return log.caption
      })
  }

  func options(_ system: String) -> LanguageModelOptions {
    LanguageModelOptions(system: system, temperature: 0.7, topP: 0.8, topK: 20, maxTokens: 4096)
  }

  @Test func ideogram46HasTheMagicPromptToo() async {
    _ = await assistant().enhance(PromptPair(prompt: "gatto", negative: ""), family: "ideogram_4.6")
    #expect(log.adapter != nil)
  }

  @Test func ideogramWritesTheCleanedCaption() async {
    let assistant = assistant()
    let current = PromptPair(prompt: "gatto", negative: "n")
    let result = await assistant.enhance(current, family: "ideogram_4", canvas: (width: 1344, height: 768))
    #expect(log.adapter?.path == "/m/qwen/magic_prompt_lora")
    #expect(
      log.requests == [
        AdapterRequest(prompt: "Aspect ratio: 7:4\nPrompt: gatto", options: options("BRIEF")),
        AdapterRequest(prompt: "Aspect ratio: 7:4\nPrompt: a cat", options: options("CAPTION")),
      ])
    #expect(result == PromptPair(prompt: Self.cleaned, negative: "n"))
    #expect(assistant.undoOffer(current: PromptPair(prompt: Self.cleaned, negative: "n")) == current)
    #expect(assistant.note == nil && assistant.failure == nil && log.plain == 0)
  }

  @Test func noCanvasMeansASquare() async {
    _ = await assistant().enhance(PromptPair(prompt: "gatto", negative: ""), family: "ideogram_4")
    #expect(log.requests.first?.prompt == "Aspect ratio: 1:1\nPrompt: gatto")
  }

  @Test func picturesStayHomeAndTheNoteSaysSo() async {
    let assistant = assistant()
    let images = EnhanceImages(start: URL(fileURLWithPath: "/tmp/a.png"))
    let result = await assistant.enhance(PromptPair(prompt: "gatto", negative: ""), family: "ideogram_4", images: images)
    #expect(result?.prompt == Self.cleaned)
    #expect(assistant.note == .magicPromptTextOnly)
    #expect(log.requests.first?.prompt == "Aspect ratio: 1:1\nPrompt: gatto")
  }

  /// On an editing model the text is an instruction about the pictures: a caption written from it alone would be
  /// a new scene.
  @Test func editingWithPicturesSkipsTheMagicPrompt() async {
    let assistant = assistant()
    let images = EnhanceImages(start: URL(fileURLWithPath: "/tmp/start.png"))
    let result = await assistant.enhance(
      PromptPair(prompt: "cielo rosso", negative: ""), family: "ideogram_4", images: images, editsImages: true)
    #expect(result?.prompt == "plain")
    #expect(log.plain == 1 && log.requests.isEmpty && assistant.note == nil)
  }

  @Test func editingWithoutPicturesKeepsTheMagicPrompt() async {
    let result = await assistant().enhance(
      PromptPair(prompt: "gatto", negative: ""), family: "ideogram_4", editsImages: true)
    #expect(result?.prompt == Self.cleaned)
    #expect(log.plain == 0)
  }

  @Test(arguments: [true, false])
  func aBadBriefOrCaptionLeavesTheText(_ badBrief: Bool) async {
    if badBrief { log.brief = "no json" } else { log.caption = "a nice picture" }
    let assistant = assistant()
    let result = await assistant.enhance(PromptPair(prompt: "gatto", negative: ""), family: "ideogram_4")
    #expect(result == nil)
    #expect(assistant.failure == .emptyAnswer)
    #expect(assistant.working == nil)
  }

  @Test func otherFamiliesAndPlainFoldersWorkAsBefore() async {
    _ = await assistant().enhance(PromptPair(prompt: "gatto", negative: ""), family: "flux2")
    _ = await assistant(LanguageModelProfile()).enhance(PromptPair(prompt: "gatto", negative: ""), family: "ideogram_4")
    #expect(log.plain == 2 && log.requests.isEmpty)
  }

  @Test func aModelErrorIsReported() async {
    log.error = .interrupted
    let assistant = assistant()
    let result = await assistant.enhance(PromptPair(prompt: "gatto", negative: ""), family: "ideogram_4")
    #expect(result == nil)
    #expect(assistant.failure == .model(.interrupted))
  }
}
