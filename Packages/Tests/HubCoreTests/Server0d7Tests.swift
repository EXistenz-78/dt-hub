import HubKit
import Testing

@testable import HubCore

/// The move to the engine that reads Ideogram 4.6 and H3 Image natively (spec 2026-12-19).
struct Server0d7Tests {
  let old = CatalogModel(file: "ideogram_4_6_dev_i8x.ckpt", name: "Ideogram 4.6 (converted)", family: "ideogram_4")
  let ideogram4 = CatalogModel(file: "ideogram_4_i8x.ckpt", name: "Ideogram 4", family: "ideogram_4")
  let official = CatalogModel(file: "ideogram_4.6_dev_i8x.ckpt", name: "Ideogram 4.6", family: "ideogram_4.6")
  let h3 = CatalogModel(file: "minimax_h3_image_pruned_bf16_i6xh.ckpt", name: "H3 Image", family: "minimax_h3_image")

  var catalog: ModelCatalog { ModelCatalog(models: [old, ideogram4, official, h3], loras: [], fileCount: 4) }

  /// The server would run it as Ideogram 4, without references and without a word.
  @Test func aModelConvertedBeforeTheNativeSupportDoesNotRun() {
    func blocker(_ file: String) -> RunBlocker? {
      RunAvailability.blocker(connection: .connected, selectedModel: file, catalog: catalog)
    }
    #expect(blocker(old.file) == .modelOutdated)
    #expect(blocker(ideogram4.file) == nil)
    #expect(blocker(official.file) == nil)
  }

  /// The server now applies Shift to H3 Image; DT Hub keeps the trained grid, as before.
  @Test func h3ImageIsSentTheTrainedGrid() throws {
    var parameters = GenerationParameters(width: 1024, height: 1024)
    parameters.shift = 3
    parameters.resolutionDependentShift = true
    let job = try #require(
      JobComposer.batches(
        prompt: "p", negativePrompt: "", model: h3.file, family: h3.family, parameters: parameters, catalog: catalog
      ) { 1 }.first)
    #expect(job.parameters.shift == 1)
    #expect(!job.parameters.resolutionDependentShift)
  }
}
