import Foundation
import Testing

@testable import HubKit

struct ContributionContractTests {
  private func overlay(_ json: String) -> FieldOverlay {
    let value = try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    guard case .object(let object) = value else { fatalError("not an object") }
    return FieldOverlay(json: object)
  }

  @Test func fieldsAreReadByKeyAndKind() {
    let read = overlay(
      #"{"prompt":"a cat","negativePrompt":"blur","steps":4,"guidanceScale":1,"shift":3,"sampler":16,"cfgZeroStar":true,"seed":7,"randomSeed":false,"width":1024.0}"#
    )
    #expect(read.values[.prompt] == .text("a cat"))
    #expect(read.values[.steps] == .int(4))
    #expect(read.values[.guidanceScale] == .double(1))
    #expect(read.values[.sampler] == .int(16))
    #expect(read.values[.cfgZeroStar] == .bool(true))
    #expect(read.values[.randomSeed] == .bool(false))
    #expect(read.values[.width] == .int(1024))
  }

  @Test func theSamplerCanBeNamedByItsDisplayName() {
    #expect(overlay(#"{"sampler":"ddim trailing"}"#).values[.sampler] == .int(Sampler.ddimTrailing.rawValue))
    #expect(overlay(#"{"sampler":"not a sampler"}"#).isEmpty)
    #expect(overlay(#"{"sampler":99}"#).isEmpty)
  }

  @Test func unknownKeysAndValuesOfTheWrongKindAreLeftOut() {
    let read = overlay(#"{"model":"flux.ckpt","steps":"four","prompt":3,"cfgZeroStar":1,"width":1000.5,"shift":null}"#)
    #expect(read.isEmpty)
  }

  @Test func appliedValuesAreLimitedLikeTheCards() {
    let fields = overlay(#"{"width":1000,"steps":999,"guidanceScale":-4,"batchSize":20,"prompt":"x"}"#)
      .applied(to: GenerationFields())
    #expect(fields.parameters.width == 1024)
    #expect(fields.parameters.steps == GenerationParameters.stepsRange.upperBound)
    #expect(fields.parameters.guidanceScale == 0)
    #expect(fields.parameters.batchSize == GenerationParameters.batchSizeRange.upperBound)
    #expect(fields.prompt == "x")
  }

  @Test func valueOfAndSetAgreeForEveryField() {
    var fields = GenerationFields()
    for field in ContributionField.allCases {
      let value = fields.value(of: field)
      fields.set(value, for: field)
      #expect(fields.value(of: field) == value)
    }
  }

  @Test func highResIsAFieldLikeTheOtherSwitches() {
    let on = FieldOverlay(json: ["highRes": .bool(true)]).applied(to: GenerationFields())
    #expect(on.parameters.highRes && on.parameters.sizeLimit == GenerationParameters.tiledSizeRange.upperBound)
    #expect(FieldOverlay(json: ["highRes": .int(1)]).isEmpty, "a value of the wrong kind is left out")
    #expect(GenerationFields().value(of: .highRes) == .bool(true))
    #expect(ContributionField(rawValue: "highRes") == .highRes)
  }

  @Test func aPresetOfAPluginCanTurnHiResOn() throws {
    let message = Data(
      #"{"type":"presets","presets":[{"name":"PAN · Test","fields":{"steps":16,"highRes":true}},{"name":"PAN · Plain","fields":{"steps":8}}]}"#
        .utf8)
    let presets = try #require(PluginPresets(message: message)).presets
    #expect(presets.map(\.name) == ["PAN · Test", "PAN · Plain"])
    #expect(presets[0].parameters.highRes && presets[0].parameters.steps == 16)
    #expect(presets[1].parameters.highRes, "a preset that says nothing takes the default")
  }

  @Test func aContributionIsReadWithItsParts() throws {
    let message = Data(
      """
      {"type":"contribute","fields":{"steps":4},"loras":[{"file":"sun.ckpt","weight":0.6,"mode":"all"},{"weight":1}],
       "moodboard":[{"path":"/tmp/a.png","name":"Sphere"},{"path":"/tmp/b.png"},{"name":"no path"}],
       "startImage":{"path":"/tmp/s.png"},
       "pipeline":{"name":"Match","steps":[
         {"title":"Overcast","preset":" Sample · Overcast "},
         {"preset":"Sample · Match","moodboard":[{"path":"/tmp/a.png"}],"useOutputAsStart":true},
         "junk"]}}
      """.utf8)
    let contribution = try #require(PluginContribution(message: message))
    #expect(contribution.fields.values[.steps] == .int(4))
    #expect(contribution.loras.map(\.file) == ["sun.ckpt"])
    #expect(contribution.loras.first?.weight == 0.6)
    #expect(contribution.moodboard == [PluginImageRef(name: "Sphere", path: "/tmp/a.png"), PluginImageRef(name: "b.png", path: "/tmp/b.png")])
    #expect(contribution.startImage == PluginImageRef(name: "s.png", path: "/tmp/s.png"))
    let pipeline = try #require(contribution.pipeline)
    #expect(pipeline.name == "Match")
    #expect(pipeline.steps.count == 2)
    #expect(pipeline.steps[0].title == "Overcast")
    #expect(pipeline.steps[0].preset == "Sample · Overcast")
    #expect(pipeline.steps[0].useOutputAsStart == false && pipeline.steps[0].moodboard == nil)
    #expect(pipeline.steps[1].preset == "Sample · Match")
    #expect(pipeline.steps[1].moodboard?.count == 1)
    #expect(pipeline.steps[1].useOutputAsStart)
  }

  @Test func aMessageThatIsNotAnObjectOrCarriesNothingIsRecognised() {
    #expect(PluginContribution(message: Data("[1]".utf8)) == nil)
    #expect(PluginContribution(message: Data("nope".utf8)) == nil)
    #expect(PluginContribution(message: Data(#"{"type":"contribute"}"#.utf8))?.isEmpty == true)
    #expect(PluginContribution(message: Data(#"{"pipeline":{"steps":[]}}"#.utf8))?.pipeline == nil)
  }

  @Test func theFailureAnswerNamesTheProblem() {
    let data = PluginMessageType.failure("no way")
    #expect(PluginMessageType.of(data) == PluginMessageType.error)
    #expect(String(decoding: data, as: UTF8.self).contains("no way"))
  }
}

struct PluginPresetsTests {
  @Test func presetsAreReadWithTheirFieldsAndLoRAs() throws {
    let message = Data(
      """
      {"type":"presets","presets":[
        {"name":" Sample · Match ","fields":{"prompt":"match the light","negativePrompt":"blur","steps":4,"width":512,"model":"x.ckpt"},
         "loras":[{"file":"sun.ckpt","weight":0.6}]},
        {"name":"  "}, {"fields":{"steps":2}}, "junk"]}
      """.utf8)
    let presets = try #require(PluginPresets(message: message)).presets
    #expect(presets.count == 1)
    let preset = presets[0]
    #expect(preset.name == "Sample · Match" && preset.model.isEmpty)
    #expect(preset.prompt == "match the light" && preset.negativePrompt == "blur")
    #expect(preset.parameters.steps == 4 && preset.parameters.loras.map(\.file) == ["sun.ckpt"])
  }

  @Test func aMessageWithoutAPresetsListIsRefused() {
    #expect(PluginPresets(message: Data(#"{"type":"presets"}"#.utf8)) == nil)
    #expect(PluginPresets(message: Data("[1]".utf8)) == nil)
    #expect(PluginPresets(message: Data(#"{"presets":[]}"#.utf8))?.presets.isEmpty == true)
  }

  @Test func theContributionNamesAPreset() throws {
    let named = try #require(PluginContribution(message: Data(#"{"preset":"  PAN · 360 ERP  "}"#.utf8)))
    #expect(named.preset == "PAN · 360 ERP")
    #expect(!named.isEmpty)
    let empty = try #require(PluginContribution(message: Data(#"{"preset":"  "}"#.utf8)))
    #expect(empty.preset == nil)
    #expect(empty.isEmpty)
    let wrong = try #require(PluginContribution(message: Data(#"{"preset":3}"#.utf8)))
    #expect(wrong.preset == nil)
  }
}
