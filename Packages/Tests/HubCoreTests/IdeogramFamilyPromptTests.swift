import Foundation
import HubKit
import Testing

@testable import HubCore

/// The Family prompt of Ideogram 4 and 4.6: Ideogram's own magic prompt, only for language models reached through a server.
@MainActor
struct IdeogramFamilyPromptTests {
  static let server = LanguageModelDescriptor(path: "lmstudio://qwen3-vl", name: "qwen3-vl", sizeBytes: 0, supportsImages: true)
  static let local = LanguageModelDescriptor(path: "/m/qwen", name: "qwen", sizeBytes: 1, supportsImages: true)
  static let caption =
    #"{"aspect_ratio":"16:9","high_level_description":"A cat.","compositional_deconstruction":{"background":"Plain wall.","elements":[{"type":"obj","bbox":[0,0,10,10],"desc":"A grey cat."}]}}"#
  static let edit =
    #"{"target_canvas":{"aspect_ratio":"1:1"},"instruction_caption":{"high_level_instruction":"The cat from image 1 in a hat","content_change_instructions":[{"type":"object_add","desc":"Add a red hat."}],"content_that_stay_the_same":[]}}"#

  let recorder = PromptRecorder()

  func assistant(_ model: LanguageModelDescriptor) -> PromptAssistant {
    let recorder = recorder
    return PromptAssistant(
      resolve: { _, _, _ in .success(.init(model: model, profile: LanguageModelProfile())) },
      respond: { prompt, images, options, _ throws(LanguageModelError) in try await recorder.respond(prompt, images, options) },
      imageRatio: { $0.lastPathComponent == "wide.png" ? "16:9" : "1:1" })
  }

  @Test(arguments: ["ideogram_4", "ideogram_4.6"])
  func bothFamiliesHaveThePromptForServersOnly(id: String) throws {
    let family = try #require(PromptLibrary.builtIn.family(id))
    #expect(family.serverOnly && !family.negative)
    for marker in [
      "PART A: TEXT-TO-IMAGE (text_to_image_v1)", "PART B: IMAGE-TO-IMAGE (image_to_image_v1)", "SINGLE SUBJECT = SINGLE ELEMENT",
      "content_that_stay_the_same", "TARGET CANVAS", "HOW TO CHOOSE THE PART", "leave out every `bbox` field",
    ] {
      #expect(family.body.contains(marker), "\(marker)")
    }
    #expect(PromptLibrary.builtIn.system(task: .enhance, family: id).contains("You write prompts for the image model \"\(family.label)\""))
  }

  @Test func otherFamiliesAreNotServerOnly() {
    #expect(PromptLibrary.builtIn.families().filter(\.serverOnly).map(\.id).sorted() == ["ideogram_4", "ideogram_4.6"])
  }

  @Test func aServerModelGetsTheFamilyPromptAndTheRatioOfTheCanvas() async throws {
    recorder.result = .success(Self.caption)
    let result = await assistant(Self.server).enhance(
      PromptPair(prompt: "un gatto", negative: "blurry"), family: "ideogram_4.6", canvas: (1024, 576))
    let call = try #require(recorder.calls.first)
    #expect(call.prompt == "TARGET IMAGE ASPECT RATIO: 16:9 (width:height).\nUser idea: un gatto")
    #expect(call.options.system?.contains("PART A: TEXT-TO-IMAGE") == true)
    #expect(call.options.maxTokens == 4096)
    let written = try #require(result)
    #expect(written.negative == "blurry")
    #expect(!written.prompt.contains("bbox") && !written.prompt.contains("aspect_ratio"))
    #expect(
      IdeogramCaptionText.compact(written.prompt)
        == #"{"high_level_description":"A cat.","compositional_deconstruction":{"background":"Plain wall.","elements":[{"type":"obj","desc":"A grey cat."}]}}"#
    )
  }

  @Test func aLocalModelKeepsTheGenericPromptAsBefore() async throws {
    recorder.result = .success("A cat, detailed.")
    let current = PromptPair(prompt: "gatto", negative: "")
    let result = await assistant(Self.local).enhance(current, family: "ideogram_4", canvas: (1024, 1024))
    let expected = PromptBrief.enhance(current, family: nil)
    let call = try #require(recorder.calls.first)
    #expect(call.prompt == expected.prompt && call.options == expected.options)
    #expect(call.options.system?.contains("PART A") == false)
    #expect(result == PromptPair(prompt: "A cat, detailed.", negative: ""))
  }

  @Test func aServerModelWithoutTheCaptionKeepsTheAnswerAsIs() async {
    recorder.result = .success("Just a sentence.")
    let result = await assistant(Self.server).enhance(
      PromptPair(prompt: "gatto", negative: "n"), family: "ideogram_4", canvas: (512, 512))
    #expect(result == PromptPair(prompt: "Just a sentence.", negative: "n"))
  }

  @Test func anEditSendsThePicturesAndTheirRatiosAndWritesTheInstructionCaption() async throws {
    recorder.result = .success(Self.edit)
    let start = URL(fileURLWithPath: "/tmp/wide.png")
    let result = await assistant(Self.server).enhance(
      PromptPair(prompt: "metti un cappello a image 1", negative: ""), family: "ideogram_4.6",
      images: EnhanceImages(start: start), canvas: (1024, 1024), editsImages: true)
    let call = try #require(recorder.calls.first)
    #expect(call.images == [start])
    #expect(call.prompt.contains("REFERENCE IMAGE ASPECT RATIOS (width:height):\n- image 1: 16:9"))
    #expect(call.prompt.hasSuffix("USER PROMPT: metti un cappello a image 1"))
    let written = try #require(result?.prompt)
    #expect(!written.contains("target_canvas"))
    #expect(
      IdeogramCaptionText.compact(written)
        == #"{"instruction_caption":{"high_level_instruction":"The cat from image 1 in a hat","content_change_instructions":[{"type":"object_add","desc":"Add a red hat."}],"content_that_stay_the_same":[],"style_change_instructions":[],"style_that_stay_the_same":[]}}"#
    )
    // The edit goes to the model on one line, like the caption.
    #expect(!IdeogramCaptionText.forModel(written).contains("\n"))
  }

  @Test func anEditWhoseModelCannotSeeThePicturesDoesNotAskForACaptionOfTheInstruction() async throws {
    recorder.result = .success("Make it winter, snowy.")
    let blind = LanguageModelDescriptor(path: "lmstudio://text-only", name: "text-only", sizeBytes: 0, supportsImages: false)
    let recorder = recorder
    let assistant = PromptAssistant(
      resolve: { _, _, needs in
        needs.needsImages ? .failure(.imagesNotSupported) : .success(.init(model: blind, profile: LanguageModelProfile()))
      },
      respond: { prompt, images, options, _ throws(LanguageModelError) in try await recorder.respond(prompt, images, options) })
    let result = await assistant.enhance(
      PromptPair(prompt: "make it winter", negative: ""), family: "ideogram_4.6",
      images: EnhanceImages(start: URL(fileURLWithPath: "/tmp/a.png")), canvas: (1024, 1024), editsImages: true)
    let call = try #require(recorder.calls.first)
    #expect(call.options.system?.contains("PART A") == false)
    #expect(result?.prompt == "Make it winter, snowy.")
    #expect(assistant.note == .imagesNotSent)
  }

  @Test func theInstructionCaptionNeedsItsHighLevelInstruction() {
    #expect(IdeogramMagicPrompt.instructionCaption(from: #"{"instruction_caption":{"content_change_instructions":[]}}"#) == nil)
    #expect(IdeogramMagicPrompt.instructionCaption(from: "not json") == nil)
    #expect(
      IdeogramMagicPrompt.instructionCaption(
        from: #"{"instruction_caption":{"high_level_instruction":"x","content_change_instructions":[{"type":"a"}]}}"#) == nil)
  }
}
