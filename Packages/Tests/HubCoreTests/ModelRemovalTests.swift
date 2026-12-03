import Foundation
import HubKit
import Testing

@testable import HubCore

struct ModelRemovalTests {
  private func folder(json: String, files: [String]) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(json.utf8).write(to: folder.appendingPathComponent("custom.json"))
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
    let left = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("custom.json")))
    #expect((left as? [[String: Any]])?.compactMap { $0["file"] as? String } == ["b.ckpt"])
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
    #expect(try String(contentsOf: folder.appendingPathComponent("custom.json"), encoding: .utf8) == json)
  }

  @Test func aModelWithoutAnEntryLosesOnlyItsOwnFile() throws {
    let folder = try folder(json: "[]", files: ["a.ckpt", "vae_a.ckpt"])
    defer { try? FileManager.default.removeItem(at: folder) }
    let official = CatalogModel(
      file: "a.ckpt", name: "A", family: nil, details: ModelDetails(autoencoder: "vae_a.ckpt"))
    #expect(try ModelRemoval.plan(for: official, others: [], in: folder).trash == ["a.ckpt"])
  }
}
