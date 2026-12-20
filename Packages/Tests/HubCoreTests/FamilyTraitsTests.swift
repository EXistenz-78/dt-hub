import HubKit
import Testing

@testable import HubCore

struct FamilyTraitsTests {
  @Test(arguments: ["v1", "v2", "sdxl_base_v0.9", "sdxl_refiner_v0.9", "ssd_1b", "z_image"])
  func theFamiliesThatIgnoreTheMoodboardAreGreyed(family: String) {
    #expect(!FamilyTraits.of(family).usesMoodboard)
  }

  @Test(arguments: ["flux2_9b", "flux2_4b", "flux1", "qwen_image", "qwen_image_2.1", "krea_2", "ideogram_4", "sd3", "a_future_family"])
  func modernAndUnknownFamiliesUseTheMoodboard(family: String) {
    #expect(FamilyTraits.of(family).usesMoodboard)
  }

  @Test func anUnknownModelUsesTheMoodboard() {
    #expect(FamilyTraits.of(nil).usesMoodboard)
    #expect(FamilyTraits.all.usesMoodboard)
  }

  @Test(arguments: ["flux2_9b", "flux1", "qwen_image", "qwen_image_2.1", "z_image", "krea_2", "ideogram_4", "ernie_image", "sd3"])
  func flowMatchingFamiliesUseShift(family: String) {
    #expect(FamilyTraits.of(family).usesShift)
  }

  @Test(arguments: ["v1", "v2", "sdxl_base_v0.9", "ssd_1b", "kandinsky2.1", "wurstchen_v3.0_stage_c"])
  func otherDiffusionFamiliesDoNot(family: String) {
    #expect(!FamilyTraits.of(family).usesShift)
  }

  /// Kandinsky ImageSR 2.0 takes no text, no shift and no Moodboard: its Creativity is the noise level.
  @Test func kandinskySRHasNoNegativePrompt() {
    let traits = FamilyTraits.of("kandinsky_sr")
    #expect(!traits.usesNegativePrompt)
    #expect(!traits.usesShift)
    #expect(!traits.usesMoodboard)
  }

  @Test func upscalersTakeNoNegativePrompt() {
    #expect(!FamilyTraits.of("seedvr2_7b").usesNegativePrompt)
    #expect(FamilyTraits.of("sdxl_base_v0.9").usesNegativePrompt)
  }

  /// The Family prompt's header (`negative: true|false`) is the one place that says whether a family reads a
  /// negative prompt: the field and what RUN sends follow it, so a new Family prompt needs nothing else.
  @Test func theNegativePromptFollowsTheFamilyPrompts() {
    let families = PromptLibrary.builtIn.families()
    #expect(!families.isEmpty)
    for family in families {
      #expect(FamilyTraits.of(family.id).usesNegativePrompt == family.negative, "\(family.id)")
    }
  }

  @Test(arguments: ["krea_2", "qwen_image", "sdxl_base_v0.9", "v1", "moss_image", "ernie_image", "cosmos2.5_2b"])
  func familiesWhosePromptAsksForItShowTheNegativePrompt(family: String) {
    #expect(FamilyTraits.of(family).usesNegativePrompt)
  }

  @Test(arguments: [
    "flux1", "flux2", "flux2_4b", "flux2_9b", "flux3_5b", "z_image", "hidream_i1", "qwen_image_2.1", "ltx2.3",
    "minimax_h3", "seedvr2_3b", "svd_i2v", "ideogram_4", "ideogram_4.6",
  ])
  func familiesThatDoNotReadItHideIt(family: String) {
    #expect(!FamilyTraits.of(family).usesNegativePrompt)
  }

  @Test(arguments: ["sd3", "wan_v2.1_14b", "a_future_family"])
  func aFamilyWithNoPromptYetKeepsTheField(family: String) {
    #expect(FamilyTraits.of(family).usesNegativePrompt)
  }

  @Test func anUnknownFamilyShowsEverything() {
    #expect(FamilyTraits.of(nil) == .all)
    #expect(FamilyTraits.of("some_future_model") == .all)
  }
}

struct LoRACompatibilityTests {
  let catalog = ModelCatalog(
    models: [],
    loras: [
      CatalogLoRA(file: "b.safetensors", name: "Beta", family: "flux2_9b"),
      CatalogLoRA(file: "a.safetensors", name: "Alpha", family: "flux2_9b"),
      CatalogLoRA(file: "q.safetensors", name: "Qwen style", family: "qwen_image"),
      CatalogLoRA(file: "u.safetensors", name: "Unknown", family: nil),
    ],
    fileCount: 4)

  @Test func offersTheFamilyThenTheUnknownOnes() {
    #expect(catalog.loras(for: "flux2_9b").map(\.name) == ["Alpha", "Beta", "Unknown"])
  }

  @Test func offersEverythingForAnUnknownModelFamily() {
    #expect(catalog.loras(for: nil).count == 4)
  }

  @Test func statusSaysWhyALoRAIsNotSent() {
    #expect(catalog.status(of: LoRASelection(file: "a.safetensors"), family: "flux2_9b") == .usable)
    #expect(catalog.status(of: LoRASelection(file: "u.safetensors"), family: "flux2_9b") == .usable)
    #expect(catalog.status(of: LoRASelection(file: "q.safetensors"), family: "flux2_9b") == .otherFamily("qwen_image"))
    #expect(catalog.status(of: LoRASelection(file: "gone.safetensors"), family: "flux2_9b") == .notOnServer)
  }
}

struct JobComposerTests {
  let catalog = ModelCatalog(
    models: [],
    loras: [
      CatalogLoRA(file: "a.safetensors", name: "Alpha", family: "flux2_9b"),
      CatalogLoRA(file: "q.safetensors", name: "Qwen style", family: "qwen_image"),
    ],
    fileCount: 2)

  func compose(family: String?, _ parameters: GenerationParameters) -> [GenerationJob] {
    JobComposer.batches(
      prompt: "fox", negativePrompt: "blurry", model: "m.ckpt", family: family,
      parameters: parameters, catalog: catalog) { 7 }
  }

  @Test func everyBatchRecordsHowManyMoodboardPicturesWent() {
    let jobs = JobComposer.batches(
      prompt: "fox", negativePrompt: "", model: "m.ckpt", family: nil, parameters: GenerationParameters(batchCount: 2),
      catalog: catalog, moodboardCount: 3) { 7 }
    #expect(jobs.count == 2 && jobs.allSatisfy { $0.moodboardCount == 3 })
    #expect(compose(family: nil, .default).allSatisfy { $0.moodboardCount == 0 })
  }

  @Test func everyBatchRecordsTheMaskSettings() {
    let settings = MaskSettings(blur: 4, outset: 6, preserveOriginal: false)
    let jobs = JobComposer.batches(
      prompt: "fox", negativePrompt: "", model: "m.ckpt", family: nil, parameters: GenerationParameters(batchCount: 2),
      catalog: catalog, maskSettings: settings) { 7 }
    #expect(jobs.count == 2 && jobs.allSatisfy { $0.maskSettings == settings })
    #expect(compose(family: nil, .default).allSatisfy { $0.maskSettings == nil })
  }

  @Test func everyBatchRecordsTheStrengthOfTheStartImage() {
    let parameters = GenerationParameters(batchCount: 2)
    let withImage = JobComposer.batches(
      prompt: "fox", negativePrompt: "", model: "m.ckpt", family: nil, parameters: parameters,
      catalog: catalog, imageStrength: 0.6) { 7 }
    #expect(withImage.count == 2)
    #expect(withImage.allSatisfy { $0.imageStrength == 0.6 })
    #expect(compose(family: nil, parameters).allSatisfy { $0.imageStrength == nil })
  }

  @Test func sendsOnlyTheUsableLoRAs() {
    let parameters = GenerationParameters(loras: [
      LoRASelection(file: "a.safetensors", weight: 0.8), LoRASelection(file: "q.safetensors"),
      LoRASelection(file: "gone.safetensors"),
    ])
    let jobs = compose(family: "flux2_9b", parameters)
    #expect(jobs[0].parameters.loras == [LoRASelection(file: "a.safetensors", weight: 0.8)])
  }

  @Test func keepsTheNegativePromptWhereTheFamilyUsesIt() {
    #expect(compose(family: "sdxl_base_v0.9", .default)[0].negativePrompt == "blurry")
    #expect(compose(family: "seedvr2_7b", .default)[0].negativePrompt == "")
  }

  @Test func turnsCFGZeroOffWhereTheFamilyHasNoShift() {
    let parameters = GenerationParameters(cfgZeroStar: true)
    #expect(!compose(family: "v1", parameters)[0].parameters.cfgZeroStar)
    #expect(compose(family: "flux2_9b", parameters)[0].parameters.cfgZeroStar)
  }

  @Test func splitsIntoBatchesWithTheirSeeds() {
    let jobs = compose(family: "flux2_9b", GenerationParameters(seed: 3, randomSeed: false, batchCount: 2))
    #expect(jobs.map(\.parameters.seed) == [3, 4])
    #expect(jobs.allSatisfy { $0.prompt == "fox" && $0.model == "m.ckpt" })
  }
}
