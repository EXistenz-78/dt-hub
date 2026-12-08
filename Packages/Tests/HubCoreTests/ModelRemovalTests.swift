import Foundation
import HubKit
import Testing

@testable import HubCore

struct ModelRemovalTests {
  private func folder(json: String, files: [String]) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(json.utf8).write(to: folder.appendingPathComponent("DTH_models.json"))
    for file in files { try Data().write(to: folder.appendingPathComponent(file)) }
    return folder
  }

  private let json = #"""
    [{"file":"a.ckpt","clip_encoder":"a.ckpt","text_encoder":"shared.ckpt","autoencoder":"vae_a.ckpt"},
     {"file":"b.ckpt","text_encoder":"shared.ckpt","autoencoder":"vae_b.ckpt"}]
    """#
  private let files = ["a.ckpt", "a.ckpt-tensordata", "b.ckpt", "shared.ckpt", "vae_a.ckpt", "vae_b.ckpt"]
  private let model = CatalogModel(file: "a.ckpt", name: "A", family: nil)

  @Test func sharedFilesStayAndTheEntryGoes() throws {
    let folder = try folder(json: json, files: files)
    defer { try? FileManager.default.removeItem(at: folder) }
    let plan = try ModelRemoval.plan(for: model, others: [], in: folder)
    #expect(plan.trash == ["a.ckpt", "vae_a.ckpt"])
    #expect(plan.kept == ["shared.ckpt"])
    var trashed: [String] = []
    try ModelRemoval.perform(plan, in: folder) { trashed.append($0.lastPathComponent) }
    #expect(trashed == ["a.ckpt", "a.ckpt-tensordata", "vae_a.ckpt"])
    let left = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("DTH_models.json")))
    #expect((left as? [[String: Any]])?.compactMap { $0["file"] as? String } == ["b.ckpt"])
  }

  /// A hand-made card must not send a folder to the Trash.
  @Test func aNameThatIsNotAFileNeverReachesTheTrash() throws {
    let folder = try folder(json: #"[{"file":".."}]"#, files: [])
    defer { try? FileManager.default.removeItem(at: folder) }
    let plan = try ModelRemoval.plan(for: CatalogModel(file: "..", name: "x", family: nil), others: [], in: folder)
    #expect(plan.trash.isEmpty && plan.kept.isEmpty)
  }

  @Test func aFileOfAModelOutsideTheListStays() throws {
    let folder = try folder(json: json, files: files)
    defer { try? FileManager.default.removeItem(at: folder) }
    let plan = try ModelRemoval.plan(for: model, others: ["vae_a.ckpt"], in: folder)
    #expect(plan.trash == ["a.ckpt"])
  }

  @Test func anUnreadableListStopsEverything() throws {
    let folder = try folder(json: "{", files: files)
    defer { try? FileManager.default.removeItem(at: folder) }
    #expect(throws: ModelRemoval.Failure.unreadableList) {
      try ModelRemoval.plan(for: model, others: [], in: folder)
    }
  }

  @Test func aModelFileThatCannotBeTrashedChangesNothing() throws {
    let folder = try folder(json: json, files: files)
    defer { try? FileManager.default.removeItem(at: folder) }
    let plan = try ModelRemoval.plan(for: model, others: [], in: folder)
    #expect(throws: CocoaError.self) {
      try ModelRemoval.perform(plan, in: folder) { _ in throw CocoaError(.fileWriteNoPermission) }
    }
    #expect(try String(contentsOf: folder.appendingPathComponent("DTH_models.json"), encoding: .utf8) == json)
  }

  @Test func aModelWithoutAnEntryLosesOnlyItsOwnFile() throws {
    let folder = try folder(json: "[]", files: ["a.ckpt", "vae_a.ckpt"])
    defer { try? FileManager.default.removeItem(at: folder) }
    let official = CatalogModel(
      file: "a.ckpt", name: "A", family: nil, details: ModelDetails(autoencoder: "vae_a.ckpt"))
    #expect(try ModelRemoval.plan(for: official, others: [], in: folder).trash == ["a.ckpt"])
  }

  private let other = #"[{"file":"c.ckpt","autoencoder":"vae_a.ckpt"}]"#

  private func addCustom(_ text: String, to folder: URL) throws {
    try Data(text.utf8).write(to: folder.appendingPathComponent("custom.json"))
  }

  @Test func anEncoderUsedByAModelOnlyInCustomJSONStays() throws {
    let folder = try folder(json: json, files: files + ["c.ckpt"])
    defer { try? FileManager.default.removeItem(at: folder) }
    try addCustom(other, to: folder)
    let plan = try ModelRemoval.plan(for: model, others: [], in: folder)
    #expect(plan.trash == ["a.ckpt"])
    #expect(plan.kept.contains("vae_a.ckpt"))
  }

  @Test func aStaleCustomEntryDoesNotKeepFiles() throws {
    let folder = try folder(json: json, files: files)
    defer { try? FileManager.default.removeItem(at: folder) }
    try addCustom(other, to: folder)
    #expect(try ModelRemoval.plan(for: model, others: [], in: folder).trash == ["a.ckpt", "vae_a.ckpt"])
  }

  @Test func theModelsOwnCustomEntryDoesNotKeepItsFiles() throws {
    let folder = try folder(json: json, files: files)
    defer { try? FileManager.default.removeItem(at: folder) }
    try addCustom(json, to: folder)
    // b.ckpt is on disk, so its entry in custom.json keeps the shared encoder; a.ckpt's own entry keeps nothing.
    #expect(try ModelRemoval.plan(for: model, others: [], in: folder).trash == ["a.ckpt", "vae_a.ckpt"])
  }

  @Test func customJSONIsNeverWritten() throws {
    let folder = try folder(json: json, files: files)
    defer { try? FileManager.default.removeItem(at: folder) }
    try addCustom(json, to: folder)
    try ModelRemoval.perform(try ModelRemoval.plan(for: model, others: [], in: folder), in: folder) { _ in }
    #expect(try String(contentsOf: folder.appendingPathComponent("custom.json"), encoding: .utf8) == json)
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("custom.json.bak-dthub").path))
    #expect(try DTHCardsFile(folder: folder, kind: .models).read()?.keys.sorted() == ["b.ckpt"])
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("DTH_models.json.bak").path))
  }

  @Test func anUnreadableCustomJSONStopsEverything() throws {
    let folder = try folder(json: json, files: files)
    defer { try? FileManager.default.removeItem(at: folder) }
    try addCustom("{", to: folder)
    #expect(throws: ModelRemoval.Failure.unreadableList) {
      try ModelRemoval.plan(for: model, others: [], in: folder)
    }
  }
}
