import Foundation
import Testing

@testable import HubKit

struct DTHCardsTests {
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dth-\(UUID().uuidString)", isDirectory: true)

  private var file: DTHCardsFile { DTHCardsFile(folder: folder, kind: .models) }

  private func write(_ text: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file.url)
  }

  private func name(_ data: Data?) -> String? {
    data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }?["name"] as? String
  }

  @Test func concurrentChangesKeepEveryCard() async throws {
    try write("[]")
    let list = file
    try await withThrowingTaskGroup(of: Void.self) { group in
      for index in 0..<50 {
        group.addTask {
          try DTHCardsFile.exclusively {
            var cards = try list.read() ?? [:]
            cards["\(index).ckpt"] = Data(#"{"file":"\#(index).ckpt"}"#.utf8)
            try list.write(cards)
          }
        }
      }
      try await group.waitForAll()
    }
    #expect(try list.read()?.count == 50)
  }

  /// A folder macOS does not let DT Hub into is not an empty one.
  @Test func aFileThatCannotBeReachedIsUnreadableNotMissing() throws {
    try write("[]")
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
    #expect(throws: DTHCardsError.unreadable(file.url)) { try file.read() }
  }

  @Test func theNamesOfTheFiles() {
    #expect(DTHCardKind.models.fileName == "DTH_models.json" && DTHCardKind.models.originalName == "custom.json")
    #expect(DTHCardKind.loras.fileName == "DTH_loras.json" && DTHCardKind.loras.originalName == "custom_lora.json")
    #expect(file.url.lastPathComponent == "DTH_models.json")
  }

  @Test func missingFileIsNil() throws {
    #expect(try file.read() == nil)
  }

  @Test func entriesWithoutFileAreSkippedAndTheFirstWins() throws {
    try write(#"[{"file":"a.ckpt","name":"1"},{"file":"a.ckpt","name":"2"},{"name":"x"},{"file":""}, 7]"#)
    let cards = try #require(try file.read())
    #expect(Array(cards.keys) == ["a.ckpt"])
    #expect(name(cards["a.ckpt"]) == "1")
  }

  @Test func brokenFileThrows() throws {
    try write("{")
    #expect(throws: DTHCardsError.unreadable(file.url)) { try file.read() }
    try write(#"{"file":"a.ckpt"}"#)
    #expect(throws: DTHCardsError.unreadable(file.url)) { try file.read() }
  }

  @Test func writeKeepsABackupOfThePreviousContent() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try file.write(["a.ckpt": Data(#"{"file":"a.ckpt","name":"a"}"#.utf8)])
    try file.write(["b.ckpt": Data(#"{"file":"b.ckpt","name":"b"}"#.utf8)])
    #expect(try file.read()?.keys.sorted() == ["b.ckpt"])
    let backup = folder.appendingPathComponent("DTH_models.json.bak")
    #expect(try DTHCardsFile.read(backup)?.keys.sorted() == ["a.ckpt"])
  }

  @Test func theCardsAreWrittenInTheOrderOfTheirFiles() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try file.write(["b.ckpt": Data(#"{"file":"b.ckpt"}"#.utf8), "a.ckpt": Data(#"{"file":"a.ckpt"}"#.utf8)])
    let list = try JSONSerialization.jsonObject(with: Data(contentsOf: file.url)) as? [[String: Any]]
    #expect(list?.compactMap { $0["file"] as? String } == ["a.ckpt", "b.ckpt"])
  }
}
