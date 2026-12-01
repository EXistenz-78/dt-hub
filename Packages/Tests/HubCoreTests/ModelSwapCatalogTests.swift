import Foundation
import HubKit
import Testing

@testable import HubCore

/// What the app reads is the catalog of the monitor, with the user's LoRA values on it: nothing the swaps need may get
/// lost on the way.
@MainActor
struct ModelSwapCatalogTests {
  let server = ModelCatalog(
    models: [CatalogModel(file: "m.ckpt", name: "M", family: "f", details: ModelDetails(textEncoder: "te.ckpt"))],
    loras: [CatalogLoRA(file: "x_lora_f16.ckpt", name: "X", family: "f")], fileCount: 4, upscalers: ["4x_f16.ckpt"],
    faceRestorers: ["restoreformer_f16.ckpt"], files: ["m.ckpt", "te.ckpt", "te_i8x.ckpt", "x_lora_f16.ckpt"])

  @Test func theMonitorsCatalogKeepsTheFilesAndTheChosenOneResolves() async throws {
    let monitor = ConnectionMonitor()
    await monitor.replaceBackend(FakeBackend(.success(server)))
    let catalog = monitor.catalog
    #expect(catalog.files == server.files && catalog.addableFiles == ["te.ckpt", "te_i8x.ckpt"])
    #expect(catalog.upscalers == server.upscalers && catalog.faceRestorers == server.faceRestorers)
    let store = ModelSwapStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("s-\(UUID()).json"))
    store.add("te_i8x.ckpt", to: "m.ckpt", .textEncoder, original: "te.ckpt")
    let resolved = store.resolve(model: try #require(catalog.model(forFile: "m.ckpt")), files: Set(catalog.files))
    #expect(resolved.swap == ModelSwap(textEncoder: "te_i8x.ckpt") && resolved.missing.isEmpty)
  }

  @Test func aJobMadeAgainAtAnotherSizeKeepsItsFiles() {
    var parameters = GenerationParameters.default
    parameters.width = 512
    let job = GenerationJob(
      prompt: "p", negativePrompt: "n", model: "m.ckpt", parameters: parameters, imageStrength: 0.5, moodboardCount: 2,
      modelSwap: ModelSwap(autoencoder: "v.ckpt"))
    let made = job.sized(width: 3000, height: 2000)
    #expect(made.parameters.width == 3000 && made.parameters.height == 2000)
    #expect(made.modelSwap == job.modelSwap && made.prompt == "p" && made.negativePrompt == "n")
    #expect(made.imageStrength == 0.5 && made.moodboardCount == 2)
  }
}
