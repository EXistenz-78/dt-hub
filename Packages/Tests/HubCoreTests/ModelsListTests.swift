import Foundation
import HubKit
import Testing

@testable import HubCore

@MainActor
struct ModelsListTests {
  private func model(_ file: String, _ name: String, _ family: String?, te: String? = nil, remote: Bool = false) -> CatalogModel {
    CatalogModel(file: file, name: name, family: family, isRemote: remote, details: ModelDetails(textEncoder: te))
  }

  private var models: [CatalogModel] {
    [
      model("z.ckpt", "Zeta", "z_image", te: "qwen_4b.ckpt"), model("a.ckpt", "Alpha", "z_image"),
      model("k.ckpt", "Krea", "krea_2"), model("f.ckpt", "Flux", "flux2_9b"), model("u.ckpt", "Mystery", nil),
      model("c.ckpt", "Cloud", "krea_2", remote: true),
    ]
  }

  @Test func theInstalledModelsByFamilyWithTheChosenOnesFirst() {
    let groups = ModelsList.groups(models, currentFile: "k.ckpt", query: "")
    #expect(groups.map(\.family) == ["krea_2", "flux2_9b", "z_image", nil])
    #expect(groups.map(\.isCurrent) == [true, false, false, false])
    #expect(groups[0].models.map(\.name) == ["Krea"], "a cloud model is not installed")
    #expect(groups[2].models.map(\.name) == ["Alpha", "Zeta"])
    #expect(ModelsList.groups(models, currentFile: nil, query: "").map(\.family) == ["flux2_9b", "krea_2", "z_image", nil])
  }

  @Test func theSearchLooksAtNamesFamiliesAndFiles() {
    func found(_ query: String) -> [String] {
      ModelsList.groups(models, currentFile: nil, query: query).flatMap(\.models).map(\.name)
    }
    #expect(found("alp") == ["Alpha"])
    #expect(found("QWEN_4B") == ["Zeta"])
    #expect(found("flux2") == ["Flux"])
    #expect(found(" k.ckpt ") == ["Krea"])
    #expect(found("nothing").isEmpty)
  }

  @Test func oneCardIsOpenAtATimeAndTheLastOneIsRemembered() {
    let state = ModelsListState()
    state.toggle(model: "a.ckpt")
    #expect(state.openFile == "a.ckpt")
    state.toggle(model: "z.ckpt")
    #expect(state.openFile == "z.ckpt")
    state.toggle(model: "z.ckpt")
    #expect(state.openFile == nil && state.lastOpened == "z.ckpt")
  }

  @Test func theChosenFamilyIsOpenAtFirstAndASearchOpensAll() {
    let state = ModelsListState()
    let groups = ModelsList.groups(models, currentFile: "k.ckpt", query: "")
    #expect(state.isOpen(groups[0], query: "") && !state.isOpen(groups[1], query: ""))
    #expect(state.isOpen(groups[1], query: "x"))
    state.toggle(groups[1])
    state.toggle(groups[0])
    #expect(!state.isOpen(groups[0], query: "") && state.isOpen(groups[1], query: ""))
    let unknown = groups[3]
    state.toggle(unknown)
    #expect(state.isOpen(unknown, query: ""))
  }
}
