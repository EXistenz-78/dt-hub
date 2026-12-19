import Foundation
import Testing

@testable import HubCore

struct IdeogramMagicPromptTests {
  @Test func bothIdeogramFamiliesHaveTheMagicPrompt() {
    #expect(IdeogramMagicPrompt.families == ["ideogram_4", "ideogram_4.6"])
  }

  let folder = URL(fileURLWithPath: "/m/qwen", isDirectory: true)
  let prompts = #"{"text_to_image_brief":{"text":"BRIEF"},"text_to_image_caption":{"text":"CAPTION"}}"#
  let config = #"{"r":128,"lora_alpha":32}"#

  func load(_ files: [String: String], present: [String]) -> (profile: LanguageModelProfile, read: [String]) {
    var read: [String] = []
    let profile = LanguageModelProfile.load(
      folder: folder,
      read: { url in
        read.append(url.lastPathComponent)
        return files.first { url.path.hasSuffix($0.key) }.map { Data($0.value.utf8) }
      },
      exists: { url in present.contains { url.path.hasSuffix($0) } })
    return (profile, read)
  }

  @Test func findsTheAdapterWithoutReadingItsWeights() {
    let (profile, read) = load(
      ["magic_prompt_lora/system_prompts.json": prompts, "magic_prompt_lora/adapter_config.json": config],
      present: ["magic_prompt_lora/adapter_model.safetensors"])
    let magic = profile.magicPrompt
    #expect(magic?.adapter.path == "/m/qwen/magic_prompt_lora")
    #expect(magic?.briefSystem == "BRIEF" && magic?.captionSystem == "CAPTION")
    #expect(magic?.temperature == 0.7 && magic?.topP == 0.8 && magic?.topK == 20 && magic?.maxTokens == 4096)
    #expect(!read.contains("adapter_model.safetensors"))
    #expect(profile.pup == nil)
  }

  @Test(arguments: ["weights", "config", "prompts", "brokenPrompts"])
  func anIncompleteFolderCountsAsMissing(_ missing: String) {
    var files = ["magic_prompt_lora/system_prompts.json": prompts, "magic_prompt_lora/adapter_config.json": config]
    var present = ["magic_prompt_lora/adapter_model.safetensors"]
    if missing == "weights" { present = [] }
    if missing == "config" { files["magic_prompt_lora/adapter_config.json"] = nil }
    if missing == "prompts" { files["magic_prompt_lora/system_prompts.json"] = nil }
    if missing == "brokenPrompts" { files["magic_prompt_lora/system_prompts.json"] = #"{"text_to_image_brief":{"text":"B"}}"# }
    #expect(load(files, present: present).profile.magicPrompt == nil)
  }

  @Test func theFoldersSamplingValuesWin() {
    let (profile, _) = load(
      [
        "magic_prompt_lora/system_prompts.json": prompts, "magic_prompt_lora/adapter_config.json": config,
        "magic_prompt_lora/generation_config.json": #"{"temperature":0.3,"top_p":0.5,"top_k":5}"#,
      ], present: ["magic_prompt_lora/adapter_model.safetensors"])
    #expect(profile.magicPrompt?.temperature == 0.3 && profile.magicPrompt?.topP == 0.5 && profile.magicPrompt?.topK == 5)
  }

  @Test func theUserTurnAndTheBrief() {
    #expect(IdeogramMagicPrompt.userTurn(ratio: "7:4", prompt: "gatto") == "Aspect ratio: 7:4\nPrompt: gatto")
    #expect(IdeogramMagicPrompt.brief(from: "```json\n{\"aspect_ratio\":\"1:1\",\"prompt\":\"a cat\"}\n```") == "a cat")
    #expect(IdeogramMagicPrompt.brief(from: #"{"aspect_ratio":"1:1"}"#) == nil)
    #expect(IdeogramMagicPrompt.brief(from: "a cat") == nil)
  }

  @Test func theCaptionIsCleanedAndOrdered() {
    let answer =
      #"{"compositional_deconstruction":{"elements":[{"desc":"a/b \"q\"","bbox":[1,2,3,4],"text":"HI","type":"text"},{"desc":"città","type":"obj"}],"background":"bg"},"aspect_ratio":"1:1","extra":1,"high_level_description":"h"}"#
    #expect(
      IdeogramMagicPrompt.caption(from: answer)
        == #"{"high_level_description":"h","compositional_deconstruction":{"background":"bg","elements":[{"type":"text","text":"HI","desc":"a/b \"q\""},{"type":"obj","desc":"città"}]}}"#
    )
  }

  @Test(arguments: [
    "", "a nice prompt", #"{"high_level_description":"h"}"#,
    #"{"high_level_description":"h","compositional_deconstruction":{"background":"b","elements":[{"type":"obj"}]}}"#,
    #"{"high_level_description":"h","compositional_deconstruction":{"background":"b","elements":[{"type":"obj","desc":"d"}"#,
  ])
  func anAnswerThatIsNotACaptionIsNothing(_ answer: String) {
    #expect(IdeogramMagicPrompt.caption(from: answer) == nil)
  }
}
