import DrawThingsClient
import Foundation
import HubKit
import Testing

@testable import DTBridge

struct LocalCardsTests {
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("local-cards-\(UUID().uuidString)", isDirectory: true)

  private func write(_ name: String, _ json: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(json.utf8).write(to: folder.appendingPathComponent(name))
  }

  private func object(_ data: Data?) -> [String: Any]? {
    data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
  }

  private func card(_ file: String, _ name: String) -> Data { Data(#"{"file":"\#(file)","name":"\#(name)"}"#.utf8) }

  @Test func registrationsPreferTheLocalCard() {
    let specs = LocalCards.registrations(
      files: ["both.ckpt", "server.ckpt", "none.ckpt"], cards: ["both.ckpt": card("both.ckpt", "mine")],
      server: ["both.ckpt": card("both.ckpt", "theirs"), "server.ckpt": card("server.ckpt", "theirs")])
    #expect(specs.map(\.file) == ["both.ckpt", "server.ckpt"])
    #expect(specs.map { object($0.json)?["name"] as? String } == ["mine", "theirs"])
  }

  @Test func localLoRACardReplacesTheEcho() {
    let echo = Data(#"[{"file":"a_lora_f16.ckpt","name":"Echo","version":"krea_2","prefix":"e"}]"#.utf8)
    let merged = LocalCards.loraMetadata(
      echo: echo,
      cards: [
        "a_lora_f16.ckpt": Data(#"{"file":"a_lora_f16.ckpt","name":"Mine","version":"krea_2","prefix":"mn"}"#.utf8),
        "b_lora_f16.ckpt": Data(#"{"file":"b_lora_f16.ckpt","name":"Other","version":"krea_2","prefix":""}"#.utf8),
      ])
    let catalog = CatalogBuilder.build(files: ["a_lora_f16.ckpt", "b_lora_f16.ckpt"], modelSpecs: [:], loraMetadata: merged)
    let byFile = Dictionary(uniqueKeysWithValues: catalog.loras.map { ($0.file, $0) })
    #expect(byFile["a_lora_f16.ckpt"]?.name == "Mine" && byFile["a_lora_f16.ckpt"]?.trigger == "mn")
    #expect(byFile["b_lora_f16.ckpt"]?.name == "Other")
  }

  @Test func theCardsComeFromTheDTHFileAndCustomJSONIsIgnored() throws {
    try write("custom.json", #"[{"file":"custom.ckpt"}]"#)
    #expect(LocalCards(folder: folder).cards(.models).isEmpty)
    try write("DTH_models.json", #"[{"file":"dth.ckpt"}]"#)
    #expect(Array(LocalCards(folder: folder).cards(.models).keys) == ["dth.ckpt"])
  }

  @Test func unsavedCardsAreUsedWhenTheFileIsMissing() {
    let cards = LocalCards(folder: folder, unsaved: [.models: ["a.ckpt": card("a.ckpt", "a")]])
    #expect(Array(cards.cards(.models).keys) == ["a.ckpt"])
    #expect(cards.cards(.loras).isEmpty)
  }

  @Test func anEditCategoryAddsTheKontextModifierOnlyWhereThereIsNone() throws {
    try write(
      "DTH_loras.json",
      #"[{"file":"plain_lora_f16.ckpt","version":"krea_2"},{"file":"moss_lora_f16.ckpt","version":"moss_image","modifier":"qwenimage_edit_plus"},{"file":"other_lora_f16.ckpt","version":"v1"}]"#)
    let specs = LocalCards(folder: folder).loraSpecs(
      for: ["plain_lora_f16.ckpt", "moss_lora_f16.ckpt", "other_lora_f16.ckpt", "missing_lora_f16.ckpt"],
      edit: ["plain_lora_f16.ckpt", "moss_lora_f16.ckpt"])
    #expect(specs.map(\.file) == ["plain_lora_f16.ckpt", "moss_lora_f16.ckpt", "other_lora_f16.ckpt"])
    #expect(specs.map { object($0.json)?["modifier"] as? String } == ["kontext", "qwenimage_edit_plus", nil])
  }
}
