import Foundation
import HubKit
import Testing

@testable import DTBridge

struct DTHUpdateTests {
  private let root = FileManager.default.temporaryDirectory.appendingPathComponent("dth-update-\(UUID().uuidString)", isDirectory: true)
  private var folder: URL { root.appendingPathComponent("models", isDirectory: true) }
  private var app: URL { root.appendingPathComponent("app", isDirectory: true) }
  private var sources: DTHSources {
    DTHSources(folder: folder, appFolder: app, supportFolder: root.appendingPathComponent("support"))
  }

  private func put(_ url: URL, _ text: String = "x") throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }

  private func files(_ names: String...) throws {
    for name in names { try put(folder.appendingPathComponent(name)) }
  }

  private func card(_ file: String, _ name: String) -> String { #"{"file":"\#(file)","name":"\#(name)"}"# }
  private func data(_ file: String, _ name: String) -> Data { Data(card(file, name).utf8) }

  private func list(_ url: URL, _ cards: String...) throws { try put(url, "[\(cards.joined(separator: ","))]") }

  private func dth(_ kind: DTHCardKind) -> URL { DTHCardsFile(folder: folder, kind: kind).url }

  private func field(_ key: String, _ file: String, _ kind: DTHCardKind = .models) throws -> String? {
    let cards = try DTHCardsFile(folder: folder, kind: kind).read() ?? [:]
    return try cards[file].flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] }?[key] as? String
  }

  private func run(
    _ kind: DTHCardKind = .models, server: [String: Data] = [:], lists: [String: Data] = [:]
  ) throws -> DTHUpdate.Outcome {
    try DTHUpdate.run(kind, sources: sources, server: server, lists: lists)
  }

  @Test func addsFromTheFirstSourceThatDescribesTheFile() throws {
    try files("a.ckpt", "b.ckpt", "c.ckpt", "d.ckpt")
    try list(folder.appendingPathComponent("custom.json"), card("a.ckpt", "folder"))
    try list(app.appendingPathComponent("custom.json"), card("a.ckpt", "app"), card("b.ckpt", "app"))
    let outcome = try run(
      server: ["b.ckpt": data("b.ckpt", "server"), "c.ckpt": data("c.ckpt", "server")],
      lists: ["c.ckpt": data("c.ckpt", "list"), "d.ckpt": data("d.ckpt", "list")])
    #expect(outcome == DTHUpdate.Outcome(added: 4, unreadable: []))
    #expect(try field("name", "a.ckpt") == "folder")
    #expect(try field("name", "b.ckpt") == "app")
    #expect(try field("name", "c.ckpt") == "server")
    #expect(try field("dth_source", "c.ckpt") == "server")
    #expect(try field("name", "d.ckpt") == "list")
    #expect(try field("dth_source", "d.ckpt") == nil)
  }

  @Test func neverChangesOrRemovesAnExistingCard() throws {
    try files("a.ckpt")
    try list(dth(.models), card("a.ckpt", "mine"), card("gone.ckpt", "gone"))
    try list(folder.appendingPathComponent("custom.json"), card("a.ckpt", "theirs"))
    let before = try Data(contentsOf: dth(.models))
    #expect(try run().added == 0)
    #expect(try Data(contentsOf: dth(.models)) == before)
    #expect(!FileManager.default.fileExists(atPath: dth(.models).appendingPathExtension("bak").path))
  }

  @Test func ignoresFilesThatAreNotInTheFolder() throws {
    try files("a.ckpt")
    try list(folder.appendingPathComponent("custom.json"), card("a.ckpt", "a"), card("absent.ckpt", "absent"))
    #expect(try run(lists: ["other.ckpt": data("other.ckpt", "list")]).added == 1)
    #expect(try DTHCardsFile(folder: folder, kind: .models).read()?.keys.sorted() == ["a.ckpt"])
  }

  @Test func loraUpdateUsesOnlyTheTwoOriginals() throws {
    try files("x_lora_f16.ckpt", "y_lora_f16.ckpt", "z_lora_f16.ckpt")
    try list(folder.appendingPathComponent("custom_lora.json"), card("x_lora_f16.ckpt", "x"))
    try list(app.appendingPathComponent("custom_lora.json"), card("y_lora_f16.ckpt", "y"))
    let z = ["z_lora_f16.ckpt": data("z_lora_f16.ckpt", "z")]
    #expect(try run(.loras, server: z, lists: z).added == 2)
    #expect(try DTHCardsFile(folder: folder, kind: .loras).read()?.keys.sorted() == ["x_lora_f16.ckpt", "y_lora_f16.ckpt"])
  }

  @Test func lorasStayOutOfTheModels() throws {
    try files("x_lora_f16.ckpt")
    #expect(try run(lists: ["x_lora_f16.ckpt": data("x_lora_f16.ckpt", "x")]).added == 0)
  }

  @Test func anUnreadableOriginalIsNamedAndTheOthersStillCount() throws {
    try files("a.ckpt")
    try put(folder.appendingPathComponent("custom.json"), "{")
    try list(app.appendingPathComponent("custom.json"), card("a.ckpt", "app"))
    let outcome = try run()
    #expect(outcome.added == 1)
    #expect(outcome.unreadable.map(\.lastPathComponent) == ["custom.json"])
  }

  @Test func aMissingAppFolderIsFine() throws {
    try files("a.ckpt")
    try list(folder.appendingPathComponent("custom.json"), card("a.ckpt", "a"))
    #expect(try run() == DTHUpdate.Outcome(added: 1, unreadable: []))
  }

  @Test func anAppFolderThatCannotBeReachedIsNamed() throws {
    try files("a.ckpt")
    try list(app.appendingPathComponent("custom.json"), card("a.ckpt", "app"))
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: app.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path) }
    let outcome = try run()
    #expect(outcome.added == 0)
    #expect(outcome.unreadable.map(\.lastPathComponent) == ["custom.json"])
  }

  @Test func anUnreadableDTHFileIsLeftAlone() throws {
    try files("a.ckpt")
    try list(folder.appendingPathComponent("custom.json"), card("a.ckpt", "a"))
    try put(dth(.models), "{")
    #expect(throws: DTHCardsError.unreadable(dth(.models))) { try run() }
    #expect(try Data(contentsOf: dth(.models)) == Data("{".utf8))
  }

  @Test func aFolderThatCannotBeListedIsAnError() {
    #expect(throws: (any Error).self) { try run() }
  }

  @Test func originalsAreByteIdentical() throws {
    try files("a.ckpt", "b.ckpt")
    let own = folder.appendingPathComponent("custom.json")
    let other = app.appendingPathComponent("custom.json")
    try list(own, card("a.ckpt", "a"))
    try list(other, card("b.ckpt", "b"))
    let before = try [Data(contentsOf: own), Data(contentsOf: other)]
    _ = try run()
    #expect(try [Data(contentsOf: own), Data(contentsOf: other)] == before)
  }

  @Test func twiceInARowAddsOnce() throws {
    try files("a.ckpt")
    try list(folder.appendingPathComponent("custom.json"), card("a.ckpt", "a"))
    #expect(try run().added == 1)
    #expect(try run().added == 0)
  }
}
