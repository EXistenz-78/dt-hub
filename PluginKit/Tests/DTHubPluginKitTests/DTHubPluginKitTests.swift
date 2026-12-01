import Foundation
import Testing

@testable import DTHubPluginKit

@Suite("DTHubPluginKit")
struct DTHubPluginKitTests {
  @Test func theContractVersionIsStillOne() {
    #expect(DTHubContract.current == 1)
  }

  @Test func theManifestSaysWhetherThePluginNeedsAnEditModelOnlyWhenItDoes() throws {
    func keys(_ manifest: DTHubManifest) throws -> [String: Any] {
      try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(manifest)) as? [String: Any])
    }
    #expect(try keys(DTHubManifest(id: "a", name: "A"))["requiresEditModel"] == nil, "an older app is not told")
    #expect(try keys(DTHubManifest(id: "a", name: "A", requiresEditModel: true))["requiresEditModel"] as? Bool == true)
    #expect(DTHubManifest(id: "a", name: "A").requiresEditModel == nil)
  }

  @Test func aBareMessageIsAnObjectWithItsType() {
    #expect(DTHubMessage.type(of: DTHubMessage.bare("ok")) == "ok")
  }

  @Test func aQuestionWithoutTheNewKeysIsTheOldMessage() throws {
    let message = DTHubHost.llmMessage(prompt: "hi", images: [], system: nil, model: nil, options: DTHubLLMOptions())
    #expect(Set(message.keys) == ["type", "prompt", "images"])
    #expect(DTHubHost.llmMessage(prompt: "hi", images: [], system: "", model: "", options: DTHubLLMOptions()).count == 3)
  }

  @Test func theSystemPromptTheModelAndTheOptionsGoInTheMessage() throws {
    let options = DTHubLLMOptions(temperature: 1, topK: 20, maxTokens: 100, thinking: false, timeout: 900)
    let message = DTHubHost.llmMessage(
      prompt: "hi", images: ["/a.png"], system: "Be brief.", model: "mlx/pe", options: options)
    #expect(message["system"] as? String == "Be brief.")
    #expect(message["model"] as? String == "mlx/pe")
    let sent = try #require(message["options"] as? [String: Any])
    #expect(sent["temperature"] as? Double == 1)
    #expect(sent["topK"] as? Int == 20)
    #expect(sent["maxTokens"] as? Int == 100)
    #expect(sent["thinking"] as? Bool == false)
    #expect(sent["timeout"] == nil)  // the wait is this library's business
    #expect(sent["topP"] == nil)
  }

  @Test func theWaitIsFiveMinutesUnlessAskedAndNeverMoreThanHalfAnHour() {
    #expect(DTHubLLMOptions().effectiveTimeout == 300)
    #expect(DTHubLLMOptions(timeout: 900).effectiveTimeout == 900)
    #expect(DTHubLLMOptions(timeout: 99_999).effectiveTimeout == 1800)
    #expect(DTHubLLMOptions(timeout: 0).effectiveTimeout == 1)
  }

  @Test func theContextReadsTheStartImageTheMoodboardAndTheModelsWhenTheyAreThereAndNotWhenTheyAreNot() throws {
    let full = try JSONDecoder().decode(
      DTHubContext.self,
      from: Data(
        #"""
        {"type":"context","tempFolder":"/t","startImage":"/s.png","moodboard":["/m1.png","/m2.png"],
         "languageModels":[{"name":"a/b","path":"/m/a/b","supportsImages":true}]}
        """#.utf8))
    #expect(full.startImage == "/s.png")
    #expect(full.moodboard == ["/m1.png", "/m2.png"])
    #expect(full.languageModels == [DTHubLanguageModel(name: "a/b", path: "/m/a/b", supportsImages: true)])
    let old = try JSONDecoder().decode(DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t"}"#.utf8))
    #expect(old.startImage == nil && old.moodboard == nil && old.languageModels == nil)
  }

  @Test func theImageWindowIsReadAndNeverCostsTheRestOfTheContext() throws {
    let with = try JSONDecoder().decode(
      DTHubContext.self,
      from: Data(#"{"type":"context","tempFolder":"/t","startImage":"/s.png","startImageWindow":{"x":50,"y":0,"width":200,"height":200}}"#.utf8))
    #expect(with.startImageWindow == DTHubImageWindow(x: 50, y: 0, width: 200, height: 200))
    #expect(old(try contextWithoutWindow()).startImageWindow == nil)
    let broken = try JSONDecoder().decode(
      DTHubContext.self,
      from: Data(#"{"type":"context","tempFolder":"/t","startImage":"/s.png","startImageWindow":"nonsense"}"#.utf8))
    #expect(broken.startImageWindow == nil && broken.startImage == "/s.png")
  }

  @Test func theLastResultIsReadAndNeverCostsTheRestOfTheContext() throws {
    let with = try JSONDecoder().decode(
      DTHubContext.self,
      from: Data(#"{"type":"context","tempFolder":"/t","lastResult":{"path":"/r/p.png","name":"p.png"}}"#.utf8))
    #expect(with.lastResult == DTHubLastResult(path: "/r/p.png", name: "p.png"))
    let without = try JSONDecoder().decode(DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t"}"#.utf8))
    #expect(without.lastResult == nil)
    let broken = try JSONDecoder().decode(
      DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t","startImage":"/s.png","lastResult":42}"#.utf8))
    #expect(broken.lastResult == nil && broken.startImage == "/s.png")
  }

  @Test func theSchedulerIsReadAndTheAppSaysAPassCanSetIt() throws {
    let new = try JSONDecoder().decode(
      DTHubContext.self,
      from: Data(#"{"type":"context","tempFolder":"/t","schedulerField":true,"parameters":{"scheduler":4}}"#.utf8))
    #expect(new.schedulerField == true && new.parameters?.scheduler == 4)
    let before = try contextWithoutWindow()
    #expect(before.schedulerField == nil && before.parameters?.scheduler == nil)
  }

  private func contextWithoutWindow() throws -> DTHubContext {
    try JSONDecoder().decode(DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t"}"#.utf8))
  }

  private func old(_ context: DTHubContext) -> DTHubContext { context }
}

@Suite("DTHubProject")
struct DTHubProjectTests {
  @Test func decodesTheMessageOfTheApp() throws {
    let json = #"{"type":"project","name":"Campagna","folder":"/x/.dthub/plugins/a","adoptLegacy":true}"#
    let project = try JSONDecoder().decode(DTHubProject.self, from: Data(json.utf8))
    #expect(project.name == "Campagna")
    #expect(project.folder == "/x/.dthub/plugins/a")
    #expect(project.adoptLegacy)
  }

  @Test func adoptLegacyIsFalseWhenAbsent() throws {
    let json = #"{"type":"project","name":"A","folder":"/f"}"#
    #expect(try JSONDecoder().decode(DTHubProject.self, from: Data(json.utf8)).adoptLegacy == false)
  }

  @Test func aLanguageModelCarriesItsFamilyAndUseWhenTheAppSaysSo() throws {
    let json = #"{"type":"context","tempFolder":"/t","languageModels":[{"name":"pe","path":"/m/pe","supportsImages":false,"family":"qwen_image_2.1","use":"enhance"},{"name":"old","path":"/m/old","supportsImages":true}]}"#
    let context = try JSONDecoder().decode(DTHubContext.self, from: Data(json.utf8))
    #expect(context.languageModels?[0].family == "qwen_image_2.1" && context.languageModels?[0].use == "enhance")
    #expect(context.languageModels?[1].family == nil && context.languageModels?[1].use == nil)
  }

  /// The JSON the app really sends: a `PluginContext` with every kind of value.
  private let contextJSON = #"""
    {"type":"context","tempFolder":"/t","model":"m.ckpt","family":"flux2_9b",
     "parameters":{"width":832,"height":1216,"steps":8,"guidanceScale":1.5,"sampler":17,"seed":4294967295,
       "randomSeed":false,"resolutionDependentShift":true,"shift":3,"batchSize":1,"batchCount":2,
       "loras":[{"file":"x.ckpt","weight":0.6,"mode":0,"trigger":"zzz"}],
       "advanced":{"clipSkip":2,"hiresFix":true,"refinerModel":"","list":[1,2]},
       "extra":{"foo":"bar","n":1.5}}}
    """#

  @Test func theParametersOfTheTabArriveInTheContext() throws {
    let context = try JSONDecoder().decode(DTHubContext.self, from: Data(contextJSON.utf8))
    let p = try #require(context.parameters)
    #expect(p.steps == 8 && p.width == 832 && p.height == 1216 && p.guidanceScale == 1.5 && p.sampler == 17)
    #expect(p.seed == 4_294_967_295 && p.randomSeed == false && p.batchCount == 2)
    #expect(p.loras == [DTHubLoRA(file: "x.ckpt", weight: 0.6, mode: 0, trigger: "zzz")])
    #expect(p.advanced?["clipSkip"] == .number(2) && p.advanced?["hiresFix"] == .bool(true))
    #expect(p.advanced?["refinerModel"] == .string("") && p.advanced?["list"] == DTHubValue.other)
    #expect(p.extra?["foo"] == .string("bar"))
    #expect(context.model == "m.ckpt" && context.family == "flux2_9b")
  }

  @Test func aContextWithoutParametersStillDecodes() throws {
    let context = try JSONDecoder().decode(DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t"}"#.utf8))
    #expect(context.parameters == nil && context.tempFolder == "/t")
  }

  @Test func wrongTypesInParametersCostOnlyThatValue() throws {
    let json = #"{"type":"context","tempFolder":"/t","model":"m","parameters":{"steps":"twenty","width":512,"loras":"none"}}"#
    let context = try JSONDecoder().decode(DTHubContext.self, from: Data(json.utf8))
    #expect(context.parameters?.steps == nil && context.parameters?.width == 512 && context.parameters?.loras == nil)
    #expect(context.model == "m")
    let wholeWrong = try JSONDecoder().decode(
      DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t","model":"m","parameters":"oops"}"#.utf8))
    #expect(wholeWrong.parameters == nil && wholeWrong.model == "m" && wholeWrong.tempFolder == "/t")
  }

  @Test func thePromptsAndTheStrengthArriveInTheContextWhenTheAppSendsThem() throws {
    let json = #"{"type":"context","tempFolder":"/t","model":"m","prompt":"a cat","negativePrompt":"","strength":0.7}"#
    let context = try JSONDecoder().decode(DTHubContext.self, from: Data(json.utf8))
    #expect(context.prompt == "a cat" && context.negativePrompt == "" && context.strength == 0.7)
    let old = try JSONDecoder().decode(DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t"}"#.utf8))
    #expect(old.prompt == nil && old.negativePrompt == nil && old.strength == nil)
    let wrong = try JSONDecoder().decode(
      DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t","model":"m","strength":"high","prompt":5}"#.utf8))
    #expect(wrong.strength == nil && wrong.prompt == nil && wrong.model == "m")
  }

  @MainActor
  @Test func theLLMMessageCarriesTheHistoryOnlyWhenThereIsOne() {
    let turns = [DTHubLLMTurn(role: .user, text: "a"), DTHubLLMTurn(role: .assistant, text: "b")]
    let with = DTHubHost.llmMessage(
      prompt: "now", images: [], system: nil, model: nil, options: DTHubLLMOptions(), history: turns)
    let list = with["messages"] as? [[String: String]]
    #expect(list == [["role": "user", "text": "a"], ["role": "assistant", "text": "b"]])
    let without = DTHubHost.llmMessage(prompt: "now", images: [], system: nil, model: nil, options: DTHubLLMOptions())
    #expect(without["messages"] == nil)
  }

  @Test func thePromptGuideIsReadWithToleranceAndMissingMeansNil() throws {
    let json = #"{"type":"context","tempFolder":"/t","promptGuide":{"label":"Flux","usesNegative":true,"notes":"- a"}}"#
    let context = try JSONDecoder().decode(DTHubContext.self, from: Data(json.utf8))
    #expect(context.promptGuide == DTHubPromptGuide(label: "Flux", usesNegative: true, notes: "- a"))
    let none = try JSONDecoder().decode(DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t"}"#.utf8))
    #expect(none.promptGuide == nil)
    let rich = #"{"type":"context","tempFolder":"/t","promptGuide":{"label":"Flux","usesNegative":false,"notes":"- a","familyPrompt":"Rule.\n\nModel notes:\n- a","words":"60-250","maxWords":"300"}}"#
    let richContext = try JSONDecoder().decode(DTHubContext.self, from: Data(rich.utf8))
    #expect(richContext.promptGuide?.familyPrompt == "Rule.\n\nModel notes:\n- a")
    #expect(richContext.promptGuide?.words == "60-250" && richContext.promptGuide?.maxWords == "300")
    #expect(context.promptGuide?.familyPrompt == nil)
    let wrong = try JSONDecoder().decode(
      DTHubContext.self, from: Data(#"{"type":"context","tempFolder":"/t","model":"m","promptGuide":"x"}"#.utf8))
    #expect(wrong.promptGuide == nil && wrong.model == "m")
  }
}
