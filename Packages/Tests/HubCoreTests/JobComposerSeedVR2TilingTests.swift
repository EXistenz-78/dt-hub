import HubKit
import Testing

@testable import HubCore

/// SeedVR2 decodes the whole image at once unless Tiled decoding is on: past 2896×2896 the server's decoder makes a
/// tensor of width × height × 256 elements, more than a 32-bit stride holds, and the server aborts (assertion in
/// `ccv_nnc_tensor_symbol_alias_new`). The job turns Tiled decoding on for such sizes.
struct JobComposerSeedVR2TilingTests {
  let seedVR2 = CatalogModel(file: "seedvr2_7b_i8x.ckpt", name: "SeedVR2 7B", family: "seedvr2_7b")
  let flux = CatalogModel(file: "flux.ckpt", name: "Flux", family: "flux2_9b")

  func sentTiledDecoding(_ model: CatalogModel, width: Int, height: Int, tiled: Bool = false) -> [Bool] {
    var parameters = GenerationParameters()
    parameters.width = width
    parameters.height = height
    parameters.advanced.tiledDecoding = tiled
    let catalog = ModelCatalog(models: [seedVR2, flux], loras: [], fileCount: 2)
    return JobComposer.batches(
      prompt: "p", negativePrompt: "", model: model.file, family: model.family, parameters: parameters,
      catalog: catalog
    ) { 1 }.map(\.parameters.advanced.tiledDecoding)
  }

  @Test func seedVR2PastTheLimitDecodesInTiles() {
    let sent = sentTiledDecoding(seedVR2, width: 3072, height: 3072)
    #expect(!sent.isEmpty && sent.allSatisfy { $0 })
  }

  @Test func seedVR2AtTheLimitKeepsTheUsersChoice() {
    #expect(sentTiledDecoding(seedVR2, width: 2880, height: 2880).allSatisfy { !$0 })
    #expect(sentTiledDecoding(seedVR2, width: 2880, height: 2880, tiled: true).allSatisfy { $0 })
  }

  @Test func otherFamiliesAreLeftAlone() {
    #expect(sentTiledDecoding(flux, width: 3072, height: 3072).allSatisfy { !$0 })
  }

  @Test func theLimitIsTheDecodersTensorSize() {
    #expect(!SeedVR2Limits.needsTiledDecoding(family: "seedvr2_3b", width: 2896, height: 2896))
    #expect(SeedVR2Limits.needsTiledDecoding(family: "seedvr2_3b", width: 2944, height: 2880))
    #expect(!SeedVR2Limits.needsTiledDecoding(family: nil, width: 8192, height: 8192))
  }

  /// Past 16,777,215 pixels the server's SeedVR2 encoder writes only the top of the image (2^31 values in its first
  /// layer): only the custom server, which encodes such images in tiles, can run them.
  @Test func pastTheEncoderLimitOnlyTheCustomServerCanRunSeedVR2() {
    #expect(!SeedVR2Limits.needsCustomServer(family: "seedvr2_7b", width: 4032, height: 4032))
    #expect(!SeedVR2Limits.needsCustomServer(family: "seedvr2_7b", width: 4096, height: 4095))
    #expect(SeedVR2Limits.needsCustomServer(family: "seedvr2_7b", width: 4096, height: 4096))
    #expect(SeedVR2Limits.needsCustomServer(family: "seedvr2_3b", width: 5184, height: 5184))
    #expect(!SeedVR2Limits.needsCustomServer(family: "flux2_9b", width: 8192, height: 8192))
  }
}
