import CoreGraphics
import Foundation
import HubKit
import Testing

@testable import HubCore

/// The Creativity control of Kandinsky ImageSR 2.0 and how a RUN turns it into the job's strength (`t`).
struct KandinskySRComposerTests {
  let sr = CatalogModel(file: "kandinsky_sr_2.0_q8p.ckpt", name: "Kandinsky ImageSR 2.0", family: KandinskySR.family)
  let zImage = CatalogModel(file: "z_image_turbo_q8p.ckpt", name: "Z Image Turbo", family: "z_image")
  let seedvr = CatalogModel(file: "seedvr2_3b_q8p.ckpt", name: "SeedVR2 3B", family: "seedvr2_3b")

  var catalog: ModelCatalog { ModelCatalog(models: [sr, zImage, seedvr], loras: [], fileCount: 3) }

  /// The jobs of a RUN with a start image whose framed part is `window` (nil: unknown) on a `width × height` canvas.
  func jobs(
    model: CatalogModel, creativity: Int, width: Int, height: Int, window: PluginImageWindow?, strength: Double? = 1
  ) -> [GenerationJob] {
    var parameters = GenerationParameters(width: width, height: height)
    parameters.advanced.creativity = creativity
    return JobComposer.batches(
      prompt: "", negativePrompt: "", model: model.file, family: model.family, parameters: parameters,
      catalog: catalog, imageStrength: strength, startImageWindow: window) { 1 }
  }

  func square(_ side: Double) -> PluginImageWindow { PluginImageWindow(x: 0, y: 0, width: side, height: side) }

  @Test func creativity4At2xSendsStrength0_15() throws {
    let job = try #require(jobs(model: sr, creativity: 4, width: 2048, height: 2048, window: square(1024)).first)
    #expect(job.imageStrength == 0.15)
    #expect(job.scaleFactor == 2)
  }

  @Test func creativity0At1xSendsStrength0_005() throws {
    let job = try #require(jobs(model: sr, creativity: 0, width: 1024, height: 1024, window: square(1024)).first)
    #expect(job.imageStrength == 0.005)
    #expect(job.scaleFactor == 1)
    // Without the framing (a plug-in's tile, a pipeline pass) the factor is ×1.
    let unknown = try #require(jobs(model: sr, creativity: 0, width: 2048, height: 2048, window: nil).first)
    #expect(unknown.imageStrength == 0.005)
    #expect(unknown.scaleFactor == 1)
  }

  @Test func creativity8At4x() throws {
    let job = try #require(jobs(model: sr, creativity: 8, width: 2048, height: 2048, window: square(512)).first)
    #expect(job.imageStrength == 0.38)
    #expect(job.scaleFactor == 4)
  }

  @Test func otherFamiliesKeepTheirStrength() throws {
    let job = try #require(jobs(model: zImage, creativity: 8, width: 2048, height: 2048, window: square(512), strength: 0.6).first)
    #expect(job.imageStrength == 0.6)
    #expect(job.scaleFactor == nil)
    // Creativity is not theirs: the composer puts it back to its default.
    #expect(job.parameters.advanced.creativity == KandinskySR.defaultCreativity)
  }

  @Test func noStartImageRefusesTheRun() throws {
    #expect(RunAvailability.inputBlocker(family: KandinskySR.family, hasStartImage: false) == .needsStartImage)
    #expect(RunAvailability.inputBlocker(family: KandinskySR.family, hasStartImage: true) == nil)
    #expect(RunAvailability.inputBlocker(family: "z_image", hasStartImage: false) == nil)
    #expect(RunAvailability.inputBlocker(family: "seedvr2_3b", hasStartImage: false) == nil)
    #expect(RunAvailability.inputBlocker(family: nil, hasStartImage: false) == nil)
    // Should a job reach the composer all the same, it carries no strength and no factor: nothing is made up.
    let job = try #require(jobs(model: sr, creativity: 4, width: 2048, height: 2048, window: nil, strength: nil).first)
    #expect(job.imageStrength == nil)
    #expect(job.scaleFactor == nil)
  }

  @Test func creativityIsHiddenForOtherFamilies() {
    #expect(AdvancedField.creativity.card == .upscale)
    #expect(AdvancedField.creativity.isShown(for: sr, sampler: .uniPCTrailing))
    for model in [zImage, seedvr] {
      #expect(!AdvancedField.creativity.isShown(for: model, sampler: .uniPCTrailing))
    }
    var advanced = AdvancedParameters()
    #expect(advanced.creativity == KandinskySR.defaultCreativity)
    #expect(!AdvancedField.creativity.isModified(in: advanced))
    advanced.creativity = 7
    #expect(AdvancedField.creativity.isModified(in: advanced))
    #expect(advanced.hiddenModifiedFields(for: zImage, sampler: .uniPCTrailing) == [.creativity])
    advanced.reset(.creativity)
    #expect(advanced.creativity == KandinskySR.defaultCreativity)
    // Out of range values come back within 0…8.
    advanced.creativity = 12
    #expect(advanced.clamped().creativity == KandinskySR.maxCreativity)
    advanced.creativity = -3
    #expect(advanced.clamped().creativity == 0)
  }

  @Test func creativitySurvivesPresetRoundTrip() throws {
    var parameters = GenerationParameters()
    parameters.advanced.creativity = 7
    let preset = Preset(name: "SR", model: sr.file, parameters: parameters)
    let decoded = try JSONDecoder().decode(Preset.self, from: JSONEncoder().encode(preset))
    #expect(decoded.parameters.advanced.creativity == 7)
    let load = PresetLoad.of(decoded, current: GenerationFields(), catalog: catalog)
    #expect(load.parameters.advanced.creativity == 7)
    // A file saved before Creativity existed takes the default.
    let old = try JSONDecoder().decode(AdvancedParameters.self, from: Data(#"{"sharpness": 2}"#.utf8))
    #expect(old.creativity == KandinskySR.defaultCreativity)
  }

  @Test func creativitySurvivesSessionRoundTrip() throws {
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("KandinskySRComposerTests-\(UUID())", isDirectory: true)
      .appendingPathComponent("session.json")
    var parameters = GenerationParameters()
    parameters.advanced.creativity = 2
    let store = SessionStore(fileURL: file)
    try store.save(SessionSnapshot(parameters: parameters))
    #expect(store.load()?.parameters.advanced.creativity == 2)
  }

  @Test func resultInfoShowsFactorAndT() throws {
    let job = try #require(jobs(model: sr, creativity: 1, width: 2048, height: 2048, window: square(512)).first)
    let image = GeneratedImage(image: testImage(), job: job, date: Date(timeIntervalSince1970: 0), fileURL: nil, saveError: nil)
    let info = ResultInfo(image, locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
    let input = info.sections.first { $0.kind == .input }?.rows ?? []
    #expect(input.contains(ResultInfo.Row(field: .scaleFactor, value: "×4")))
    // t at full precision (0.1885 would read 0.19 with two digits).
    #expect(input.contains(ResultInfo.Row(field: .timestep, value: "0.1885")))
    #expect(!input.contains { $0.field == .imageStrength })
    // The factor is kept with the job, saved and read back.
    let decoded = try JSONDecoder().decode(GenerationJob.self, from: JSONEncoder().encode(job))
    #expect(decoded.scaleFactor == 4)
    #expect(job.sized(width: 4096, height: 4096).scaleFactor == 4)
    // Other jobs have neither row, and no key in the saved job.
    let plain = GenerationJob(prompt: "", model: "z.ckpt", parameters: GenerationParameters(), imageStrength: 0.5)
    let plainInfo = ResultInfo(GeneratedImage(image: testImage(), job: plain, date: Date(timeIntervalSince1970: 0), fileURL: nil, saveError: nil))
    let rows = plainInfo.sections.flatMap(\.rows)
    #expect(!rows.contains { $0.field == .scaleFactor || $0.field == .timestep })
    #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("scaleFactor"))
  }
}
