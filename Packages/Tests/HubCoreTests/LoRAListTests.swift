import Foundation
import HubKit
import Testing

@testable import HubCore

struct LoRAListTests {
  private let cards: [String: Data] = [
    "b_lora_f16.ckpt": Data(#"{"file":"b_lora_f16.ckpt","name":"Beta","version":"z_image"}"#.utf8),
    "a_lora_f16.ckpt": Data(#"{"file":"a_lora_f16.ckpt","name":"alpha","version":"z_image"}"#.utf8),
    "k_lora_f16.ckpt": Data(#"{"file":"k_lora_f16.ckpt","name":"Kappa","version":"krea_2"}"#.utf8),
    "u_lora_f16.ckpt": Data(#"{"file":"u_lora_f16.ckpt"}"#.utf8),
  ]

  @Test func groupsByFamilyWithTheUnknownLast() {
    let groups = LoRAList.groups(cards, query: "")
    #expect(groups.map(\.family) == ["krea_2", "z_image", nil])
    #expect(groups[1].loras.map(\.name) == ["alpha", "Beta"])
    // Without a name, the file stands for it.
    #expect(groups[2].loras.map(\.name) == ["u_lora_f16.ckpt"])
  }

  @Test func theSearchLooksAtNameFileAndFamily() {
    #expect(LoRAList.groups(cards, query: "kapp").flatMap(\.loras).map(\.file) == ["k_lora_f16.ckpt"])
    #expect(LoRAList.groups(cards, query: "a_lora").flatMap(\.loras).map(\.file).contains("a_lora_f16.ckpt"))
    #expect(LoRAList.groups(cards, query: " z_image ").flatMap(\.loras).count == 2)
    #expect(LoRAList.groups(cards, query: "nothing").isEmpty)
  }

  @MainActor @Test func sectionsAreClosedUntilOpenedAndASearchOpensThem() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("loralist-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try DTHCardsFile(folder: folder, kind: .loras).write(cards)
    let state = LoRAListState()
    state.reload(folder: folder)
    #expect(state.cards.count == 4)
    let group = try #require(LoRAList.groups(state.cards, query: "").first)
    #expect(!state.isOpen(group))
    state.toggle(group)
    #expect(state.isOpen(group))
    state.toggle(group)
    state.query = "k"
    #expect(state.isOpen(group))
  }
}
