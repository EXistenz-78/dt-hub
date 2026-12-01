import Foundation
import HubKit
import Testing

@testable import HubCore

@MainActor
struct ModelSwapStoreTests {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent("swaps-\(UUID().uuidString).json")

  private func store() -> ModelSwapStore { ModelSwapStore(fileURL: file) }

  private let model = CatalogModel(
    file: "m.ckpt", name: "M", family: "f", details: ModelDetails(textEncoder: "te.ckpt", autoencoder: "vae.ckpt"))
  private let files: Set<String> = ["m.ckpt", "te.ckpt", "vae.ckpt", "te_i8x.ckpt", "other_vae.ckpt"]

  @Test func addingAFileChoosesItAndOriginalKeepsTheList() {
    let s = store()
    s.add("te_i8x.ckpt", to: "m.ckpt", .textEncoder, original: "te.ckpt")
    #expect(s.added("m.ckpt", .textEncoder) == ["te_i8x.ckpt"] && s.selected("m.ckpt", .textEncoder) == "te_i8x.ckpt")
    #expect(s.resolve(model: model, files: files).swap == ModelSwap(textEncoder: "te_i8x.ckpt"))
    s.revert("m.ckpt", .textEncoder)
    #expect(s.selected("m.ckpt", .textEncoder) == nil && s.added("m.ckpt", .textEncoder) == ["te_i8x.ckpt"])
    #expect(s.resolve(model: model, files: files).swap == nil)
    s.select("te_i8x.ckpt", for: "m.ckpt", .textEncoder)
    s.select("never_added.ckpt", for: "m.ckpt", .textEncoder)
    #expect(s.selected("m.ckpt", .textEncoder) == "te_i8x.ckpt", "only a file of the list can be chosen")
  }

  @Test func theOriginalFileIsNotAddedAndChoosingItGoesBack() {
    let s = store()
    s.add("other_vae.ckpt", to: "m.ckpt", .vae, original: "vae.ckpt")
    s.add("vae.ckpt", to: "m.ckpt", .vae, original: "vae.ckpt")
    #expect(s.added("m.ckpt", .vae) == ["other_vae.ckpt"] && s.selected("m.ckpt", .vae) == nil)
  }

  @Test func removingTheChosenFileGoesBackToTheOriginal() {
    let s = store()
    s.add("other_vae.ckpt", to: "m.ckpt", .vae, original: "vae.ckpt")
    s.remove("other_vae.ckpt", from: "m.ckpt", .vae)
    #expect(s.added("m.ckpt", .vae).isEmpty && s.selected("m.ckpt", .vae) == nil)
  }

  @Test func bothPartsGoTogetherAndSurviveARestart() {
    let s = store()
    s.add("te_i8x.ckpt", to: "m.ckpt", .textEncoder, original: "te.ckpt")
    s.add("other_vae.ckpt", to: "m.ckpt", .vae, original: "vae.ckpt")
    #expect(store().resolve(model: model, files: files).swap == ModelSwap(textEncoder: "te_i8x.ckpt", autoencoder: "other_vae.ckpt"))
  }

  @Test func aMissingFileFallsBackToTheOriginalAndStaysChosen() {
    let s = store()
    s.add("gone.ckpt", to: "m.ckpt", .textEncoder, original: "te.ckpt")
    s.add("other_vae.ckpt", to: "m.ckpt", .vae, original: "vae.ckpt")
    let resolved = s.resolve(model: model, files: files)
    #expect(resolved.swap == ModelSwap(autoencoder: "other_vae.ckpt"))
    #expect(resolved.missing == [.textEncoder: "gone.ckpt"])
    #expect(s.selected("m.ckpt", .textEncoder) == "gone.ckpt")
  }

  @Test func aModelWithoutChoicesHasNone() {
    let resolved = store().resolve(model: model, files: files)
    #expect(resolved.swap == nil && resolved.missing.isEmpty)
  }

  @Test func aBrokenFileOrEntryDoesNotTakeTheRestAway() throws {
    try Data("nonsense".utf8).write(to: file)
    #expect(store().added("m.ckpt", .vae).isEmpty)
    try Data(
      #"{"x.ckpt":"?","m.ckpt":{"vae":{"selected":"other_vae.ckpt","added":["other_vae.ckpt",3]},"textEncoder":7}}"#.utf8
    ).write(to: file)
    let s = store()
    #expect(s.added("m.ckpt", .vae) == ["other_vae.ckpt"] && s.selected("m.ckpt", .vae) == "other_vae.ckpt")
    #expect(s.added("x.ckpt", .vae).isEmpty && s.selected("m.ckpt", .textEncoder) == nil)
  }

  @Test func theJobCarriesTheSwapAndKeepsItInThePicture() throws {
    let job = try #require(
      JobComposer.batches(
        prompt: "p", negativePrompt: "", model: "m.ckpt", family: nil, parameters: .default, catalog: .empty,
        modelSwap: ModelSwap(autoencoder: "other_vae.ckpt")
      ).first)
    #expect(job.modelSwap?.autoencoder == "other_vae.ckpt")
    let read = try JSONDecoder().decode(GenerationJob.self, from: JSONEncoder().encode(job))
    #expect(read.modelSwap == job.modelSwap)
    let none = JobComposer.batches(
      prompt: "p", negativePrompt: "", model: "m.ckpt", family: nil, parameters: .default, catalog: .empty,
      modelSwap: ModelSwap())
    #expect(none.first?.modelSwap == nil)
  }
}
