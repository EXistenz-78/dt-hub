import Foundation
import HubKit
import Testing

@testable import HubCore

/// The line beside Enhance Prompt: what the user asks of the LLM on top of the improvement.
@MainActor
struct EnhanceInstructionsTests {
  static let local = LanguageModelDescriptor(path: "/m/qwen", name: "qwen", sizeBytes: 1, supportsImages: true)
  static let server = LanguageModelDescriptor(path: "lmstudio://qwen3-vl", name: "qwen3-vl", sizeBytes: 0, supportsImages: true)
  static let armour = "cambia il vestito della ragazza in una armatura medievale"
  let recorder = PromptRecorder()

  func assistant(_ model: LanguageModelDescriptor, profile: LanguageModelProfile = LanguageModelProfile()) -> PromptAssistant {
    let recorder = recorder
    return PromptAssistant(
      resolve: { _, _, _ in .success(.init(model: model, profile: profile)) },
      respond: { prompt, images, options, _ throws(LanguageModelError) in try await recorder.respond(prompt, images, options) })
  }

  @Test func theFamilyRequestCarriesTheInstructionsAfterThePrompt() async throws {
    recorder.result = .success("A knight.")
    let result = await assistant(Self.local).enhance(
      PromptPair(prompt: "una ragazza in un prato", negative: ""), family: "flux2", instructions: "  \(Self.armour)\n")
    let call = try #require(recorder.calls.first)
    #expect(call.prompt.contains("Prompt:\nuna ragazza in un prato\n\nExtra instructions from the user"))
    #expect(call.prompt.hasSuffix("\n" + Self.armour))
    #expect(result?.prompt == "A knight.")
  }

  @Test(arguments: ["", "   \n "])
  func withoutInstructionsTheRequestIsTheUsualOne(_ instructions: String) async throws {
    recorder.result = .success("x")
    let current = PromptPair(prompt: "gatto", negative: "")
    _ = await assistant(Self.local).enhance(current, family: "flux2", instructions: instructions)
    #expect(try #require(recorder.calls.first).prompt == PromptBrief.enhance(current, family: "flux2").prompt)
  }

  @Test func aModelWithItsOwnSystemPromptGetsThemAfterTheText() async throws {
    recorder.result = .success("x")
    let profile = LanguageModelProfile(enhancePrompt: "OWN")
    _ = await assistant(Self.local, profile: profile).enhance(
      PromptPair(prompt: "gatto", negative: ""), family: "flux2", instructions: Self.armour)
    #expect(try #require(recorder.calls.first).prompt == "gatto\n\nExtra instructions: " + Self.armour)
  }

  @Test func theIdeogramRequestOfAServerCarriesThemToo() async throws {
    recorder.result = .success("x")
    _ = await assistant(Self.server).enhance(
      PromptPair(prompt: "una ragazza", negative: ""), family: "ideogram_4", canvas: (1024, 1024), instructions: Self.armour)
    let prompt = try #require(recorder.calls.first).prompt
    #expect(prompt.hasPrefix("TARGET IMAGE ASPECT RATIO: 1:1 (width:height).\nUser idea: una ragazza\nExtra instructions"))
    #expect(prompt.hasSuffix(Self.armour))
  }

  @Test func undoBringsBackTheTextWithoutTheInstructions() async {
    recorder.result = .success("A knight.")
    let current = PromptPair(prompt: "una ragazza", negative: "n")
    let assistant = assistant(Self.local)
    let result = await assistant.enhance(current, family: "flux2", instructions: Self.armour)
    #expect(assistant.undoOffer(current: result ?? current) == current)
  }
}
