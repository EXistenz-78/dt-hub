import Foundation
import HubKit
import Testing

@testable import HubCore

struct LoRARemovalTests {
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("loraremoval-\(UUID().uuidString)", isDirectory: true)
  private let lora = "x_lora_f16.ckpt"

  private func put(_ name: String, _ text: String = "x") throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: folder.appendingPathComponent(name))
  }

  private func setUp(present: Bool = true) throws {
    if present {
      try put(lora)
      try put(lora + "-tensordata")
    }
    try put("DTH_loras.json", #"[{"file":"\#(lora)"},{"file":"other_lora_f16.ckpt"}]"#)
    try put("custom_lora.json", #"[{"file":"\#(lora)"}]"#)
  }

  private func listed() throws -> [String] {
    try DTHCardsFile(folder: folder, kind: .loras).read()?.keys.sorted() ?? []
  }

  private func perform(_ plan: LoRARemoval.Plan) throws -> [String] {
    var trashed: [String] = []
    try LoRARemoval.perform(plan, in: folder) { trashed.append($0.lastPathComponent) }
    return trashed
  }

  @Test func theFileGoesToTheTrashAndTheCardAway() throws {
    try setUp()
    let plan = try LoRARemoval.plan(for: lora, in: folder)
    #expect(plan == LoRARemoval.Plan(file: lora, trashesFile: true, isUsedByModel: false))
    #expect(try perform(plan) == [lora, lora + "-tensordata"])
    #expect(try listed() == ["other_lora_f16.ckpt"])
    #expect(try Data(contentsOf: folder.appendingPathComponent("custom_lora.json")) == Data(#"[{"file":"\#(lora)"}]"#.utf8))
  }

  @Test(arguments: ["DTH_models.json", "custom.json"]) func aFileAModelNamesStays(list: String) throws {
    try setUp()
    try put("m.ckpt")
    try put(list, #"[{"file":"m.ckpt","stage_2":"\#(lora)"}]"#)
    let plan = try LoRARemoval.plan(for: lora, in: folder)
    #expect(plan == LoRARemoval.Plan(file: lora, trashesFile: false, isUsedByModel: true))
    #expect(try perform(plan).isEmpty)
    #expect(try listed() == ["other_lora_f16.ckpt"])
  }

  @Test func aFileThatIsGoneOnlyLosesItsCard() throws {
    try setUp(present: false)
    let plan = try LoRARemoval.plan(for: lora, in: folder)
    #expect(!plan.trashesFile && !plan.isUsedByModel)
    #expect(try perform(plan).isEmpty)
    #expect(try listed() == ["other_lora_f16.ckpt"])
  }

  @Test func aTrashThatFailsKeepsTheCard() throws {
    try setUp()
    let plan = try LoRARemoval.plan(for: lora, in: folder)
    #expect(throws: CocoaError.self) {
      try LoRARemoval.perform(plan, in: folder) { _ in throw CocoaError(.fileWriteNoPermission) }
    }
    #expect(try listed().contains(lora))
  }

  @Test(arguments: ["DTH_loras.json", "DTH_models.json", "custom.json"]) func anUnreadableListStopsEverything(list: String) throws {
    try setUp()
    try put(list, "{")
    #expect(throws: ModelRemoval.Failure.unreadableList) { try LoRARemoval.plan(for: lora, in: folder) }
  }

  @Test(arguments: ["../outside.ckpt", "..", "."]) func aNameThatIsNotAFileNeverReachesTheTrash(name: String) throws {
    try setUp()
    let plan = try LoRARemoval.plan(for: name, in: folder)
    #expect(!plan.trashesFile)
    #expect(try perform(plan).isEmpty)
  }
}
