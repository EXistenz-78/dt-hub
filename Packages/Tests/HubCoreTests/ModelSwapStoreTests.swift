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

  @Test func onlyThePartsWithAlternativesAreOffered() {
    let s = store()
    #expect(s.partsWithAlternatives(of: model) == [])
    // Added from another model with the same VAE: offered here too, whether chosen or not.
    s.add("other_vae.ckpt", to: "sibling.ckpt", .vae, original: "vae.ckpt")
    #expect(s.partsWithAlternatives(of: model) == [.vae])
    s.add("te_i8x.ckpt", to: "m.ckpt", .textEncoder, original: "te.ckpt")
    s.revert("m.ckpt", .textEncoder)
    #expect(s.partsWithAlternatives(of: model) == [.textEncoder, .vae])
    s.remove("other_vae.ckpt", from: "m.ckpt", .vae, original: "vae.ckpt")
    #expect(s.partsWithAlternatives(of: model) == [.textEncoder])
  }

  @Test func addingAFileChoosesItAndOriginalKeepsTheList() {
    let s = store()
    s.add("te_i8x.ckpt", to: "m.ckpt", .textEncoder, original: "te.ckpt")
    #expect(s.added("m.ckpt", .textEncoder, original: "te.ckpt") == ["te_i8x.ckpt"] && s.selected("m.ckpt", .textEncoder) == "te_i8x.ckpt")
    #expect(s.resolve(model: model, files: files).swap == ModelSwap(textEncoder: "te_i8x.ckpt"))
    s.revert("m.ckpt", .textEncoder)
    #expect(s.selected("m.ckpt", .textEncoder) == nil && s.added("m.ckpt", .textEncoder, original: "te.ckpt") == ["te_i8x.ckpt"])
    #expect(s.resolve(model: model, files: files).swap == nil)
    s.select("te_i8x.ckpt", for: "m.ckpt", .textEncoder, original: "te.ckpt")
    s.select("never_added.ckpt", for: "m.ckpt", .textEncoder, original: "te.ckpt")
    #expect(s.selected("m.ckpt", .textEncoder) == "te_i8x.ckpt", "only a file of the list can be chosen")
  }

  @Test func theOriginalFileIsNotAddedAndChoosingItGoesBack() {
    let s = store()
    s.add("other_vae.ckpt", to: "m.ckpt", .vae, original: "vae.ckpt")
    s.add("vae.ckpt", to: "m.ckpt", .vae, original: "vae.ckpt")
    #expect(s.added("m.ckpt", .vae, original: "vae.ckpt") == ["other_vae.ckpt"] && s.selected("m.ckpt", .vae) == nil)
  }

  @Test func removingTheChosenFileGoesBackToTheOriginal() {
    let s = store()
    s.add("other_vae.ckpt", to: "m.ckpt", .vae, original: "vae.ckpt")
    s.remove("other_vae.ckpt", from: "m.ckpt", .vae, original: "vae.ckpt")
    #expect(s.added("m.ckpt", .vae, original: "vae.ckpt").isEmpty && s.selected("m.ckpt", .vae) == nil)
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

  private func model(_ file: String, vae: String? = "vae.ckpt") -> CatalogModel {
    CatalogModel(file: file, name: file, family: "f", details: ModelDetails(textEncoder: "te.ckpt", autoencoder: vae))
  }

  @Test func anAddedFileIsAnAlternativeForEveryModelWithTheSameOriginal() {
    let s = store()
    s.add("other_vae.ckpt", to: "a.ckpt", .vae, original: "vae.ckpt")
    #expect(s.added("b.ckpt", .vae, original: "vae.ckpt") == ["other_vae.ckpt"])
    #expect(s.selected("b.ckpt", .vae) == nil, "listed, not chosen")
    #expect(s.added("c.ckpt", .vae, original: "else.ckpt").isEmpty)
    #expect(s.added("b.ckpt", .textEncoder, original: "vae.ckpt").isEmpty, "the two parts are apart")
    s.select("other_vae.ckpt", for: "b.ckpt", .vae, original: "vae.ckpt")
    #expect(store().selected("b.ckpt", .vae) == "other_vae.ckpt", "survives a restart")
  }

  @Test func removingAnAlternativeRemovesItForAll() {
    let s = store()
    s.add("other_vae.ckpt", to: "a.ckpt", .vae, original: "vae.ckpt")
    s.select("other_vae.ckpt", for: "b.ckpt", .vae, original: "vae.ckpt")
    s.remove("other_vae.ckpt", from: "b.ckpt", .vae, original: "vae.ckpt")
    #expect(s.added("a.ckpt", .vae, original: "vae.ckpt").isEmpty)
    #expect(s.selected("a.ckpt", .vae) == nil && s.selected("b.ckpt", .vae) == nil)
  }

  @Test func aModelThatNamesNoFileKeepsItsOwnList() {
    let s = store()
    s.add("other_vae.ckpt", to: "a.ckpt", .vae, original: nil)
    #expect(s.added("a.ckpt", .vae, original: nil) == ["other_vae.ckpt"])
    #expect(s.added("b.ckpt", .vae, original: nil).isEmpty)
  }

  /// `model-files.json` as version 2.2 writes it: lists by model.
  @Test func theOldListsBecomeSharedWithoutLosingAChoice() throws {
    try Data(
      #"{"a.ckpt":{"vae":{"selected":"x.ckpt","added":["x.ckpt","y.ckpt"]}},"b.ckpt":{"vae":{"added":["z.ckpt"]}},"away.ckpt":{"vae":{"selected":"w.ckpt","added":["w.ckpt"]}}}"#
        .utf8
    ).write(to: file)
    let s = store()
    #expect(s.added("a.ckpt", .vae, original: "vae.ckpt") == ["x.ckpt", "y.ckpt"])
    #expect(s.selected("a.ckpt", .vae) == "x.ckpt")
    s.share([model("a.ckpt"), model("b.ckpt")])
    for read in [s, store()] {
      #expect(Set(read.added("b.ckpt", .vae, original: "vae.ckpt")) == ["x.ckpt", "y.ckpt", "z.ckpt"])
      #expect(read.selected("a.ckpt", .vae) == "x.ckpt" && read.selected("b.ckpt", .vae) == nil)
      // A model that is not installed just now keeps its own.
      #expect(read.added("away.ckpt", .vae, original: nil) == ["w.ckpt"])
      #expect(read.selected("away.ckpt", .vae) == "w.ckpt")
    }
    // A choice made before the conversion follows a removal too.
    s.remove("x.ckpt", from: "b.ckpt", .vae, original: "vae.ckpt")
    #expect(s.selected("a.ckpt", .vae) == nil)
  }

  /// A newer server may describe a model with another VAE.
  @Test func aChoiceSurvivesAChangeOfTheOriginalFile() {
    let s = store()
    s.add("x.ckpt", to: "a.ckpt", .vae, original: "vae.ckpt")
    s.share([model("a.ckpt", vae: "newer.ckpt")])
    for read in [s, store()] {
      #expect(read.selected("a.ckpt", .vae) == "x.ckpt")
      #expect(read.added("a.ckpt", .vae, original: "newer.ckpt") == ["x.ckpt"])
    }
  }

  @Test func aBrokenFileOrEntryDoesNotTakeTheRestAway() throws {
    try Data("nonsense".utf8).write(to: file)
    #expect(store().added("m.ckpt", .vae, original: "vae.ckpt").isEmpty)
    try Data(
      #"{"x.ckpt":"?","m.ckpt":{"vae":{"selected":"other_vae.ckpt","added":["other_vae.ckpt",3]},"textEncoder":7}}"#.utf8
    ).write(to: file)
    let s = store()
    #expect(s.added("m.ckpt", .vae, original: "vae.ckpt") == ["other_vae.ckpt"] && s.selected("m.ckpt", .vae) == "other_vae.ckpt")
    #expect(s.added("x.ckpt", .vae, original: "vae.ckpt").isEmpty && s.selected("m.ckpt", .textEncoder) == nil)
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
