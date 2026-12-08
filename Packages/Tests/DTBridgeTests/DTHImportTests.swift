import Foundation
import HubKit
import Testing

@testable import DTBridge

struct DTHImportTests {
  private let root = FileManager.default.temporaryDirectory.appendingPathComponent("dth-import-\(UUID().uuidString)", isDirectory: true)
  private var folder: URL { root.appendingPathComponent("models", isDirectory: true) }
  private var app: URL { root.appendingPathComponent("app", isDirectory: true) }
  private var support: URL { root.appendingPathComponent("support", isDirectory: true) }
  private var sources: DTHSources { DTHSources(folder: folder, appFolder: app, supportFolder: support) }
  private var marker: URL { folder.appendingPathComponent(".DTH_import_pending") }

  private func put(_ url: URL, _ text: String = "x") throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: url)
  }

  private func models(_ files: String...) throws {
    for file in files { try put(folder.appendingPathComponent(file)) }
  }

  private func card(_ file: String, _ name: String) -> String { #"{"file":"\#(file)","name":"\#(name)"}"# }

  private func cache(_ file: String, _ cards: [(String, String)]) throws {
    var models: [String: String] = [:]
    for (name, title) in cards { models[name] = card(name, title) }
    let object: [String: Any] = ["version": 2, "checked": [String](), "models": models]
    let data = try JSONSerialization.data(withJSONObject: object)
    try put(support.appendingPathComponent(file), String(decoding: data, as: UTF8.self))
  }

  private func names(_ kind: DTHCardKind) throws -> [String: String] {
    var result: [String: String] = [:]
    for (file, data) in try DTHCardsFile(folder: folder, kind: kind).read() ?? [:] {
      result[file] = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["name"] as? String
    }
    return result
  }

  private func data(_ name: String, _ title: String) -> Data { Data(card(name, title).utf8) }

  @Test func folderOriginalWinsOverAppAndCache() throws {
    try models("a.ckpt", "b.ckpt", "l_lora_f16.ckpt")
    try put(folder.appendingPathComponent("custom.json"), "[\(card("a.ckpt", "folder"))]")
    try put(app.appendingPathComponent("custom.json"), "[\(card("a.ckpt", "app")),\(card("b.ckpt", "app"))]")
    try cache("custom-models.json", [("a.ckpt", "cache"), ("b.ckpt", "cache")])
    try put(folder.appendingPathComponent("custom_lora.json"), "[\(card("l_lora_f16.ckpt", "lora"))]")
    let report = DTHImport.createIfMissing(sources)
    #expect(report == DTHImportReport())
    #expect(try names(.models) == ["a.ckpt": "folder", "b.ckpt": "app"])
    #expect(try names(.loras) == ["l_lora_f16.ckpt": "lora"])
    #expect(FileManager.default.fileExists(atPath: marker.path))
  }

  @Test func legacyCacheKeepsModelsNoOriginalHas() throws {
    try models("kroma.ckpt", "k_lora_f16.ckpt")
    try cache("custom-models.json", [("kroma.ckpt", "Kroma")])
    try cache("custom-loras.json", [("k_lora_f16.ckpt", "K")])
    _ = DTHImport.createIfMissing(sources)
    #expect(try names(.models) == ["kroma.ckpt": "Kroma"])
    #expect(try names(.loras) == ["k_lora_f16.ckpt": "K"])
  }

  @Test func onlyFilesOnDiskAreImported() throws {
    try models("here.ckpt")
    try put(folder.appendingPathComponent("custom.json"), "[\(card("here.ckpt", "h")),\(card("gone.ckpt", "g"))]")
    _ = DTHImport.createIfMissing(sources)
    #expect(try names(.models) == ["here.ckpt": "h"])
  }

  @Test(arguments: ["{", "[]"])
  func existingDTHFileIsNeverTouched(content: String) throws {
    try models("a.ckpt")
    let url = folder.appendingPathComponent("DTH_models.json")
    try put(url, content)
    try put(folder.appendingPathComponent("DTH_loras.json"), "[]")
    try put(folder.appendingPathComponent("custom.json"), "[\(card("a.ckpt", "a"))]")
    let report = DTHImport.createIfMissing(sources)
    #expect(try String(contentsOf: url, encoding: .utf8) == content)
    #expect(!FileManager.default.fileExists(atPath: marker.path))
    #expect(report.unreadable.map(\.lastPathComponent) == (content == "{" ? ["DTH_models.json"] : []))
  }

  @Test func missingFolderWritesNothing() {
    #expect(DTHImport.createIfMissing(sources) == DTHImportReport())
    #expect(!FileManager.default.fileExists(atPath: folder.path))
  }

  @Test func unreadableOriginalIsReportedAndOthersStillImported() throws {
    try models("a.ckpt")
    try put(folder.appendingPathComponent("custom.json"), "{")
    try cache("custom-models.json", [("a.ckpt", "cache")])
    let report = DTHImport.createIfMissing(sources)
    #expect(report.unreadable.map(\.lastPathComponent) == ["custom.json"])
    #expect(try names(.models) == ["a.ckpt": "cache"])
  }

  @Test func originalsAreByteIdenticalAfterImport() throws {
    try models("a.ckpt")
    let url = folder.appendingPathComponent("custom.json")
    let text = "[ \(card("a.ckpt", "a")) ]\n"
    try put(url, text)
    _ = DTHImport.createIfMissing(sources)
    #expect(try String(contentsOf: url, encoding: .utf8) == text)
    #expect(!FileManager.default.fileExists(atPath: url.appendingPathExtension("bak").path))
  }

  @Test func aFolderThatCannotBeWrittenKeepsTheCardsInTheReport() throws {
    try models("a.ckpt")
    try put(folder.appendingPathComponent("custom.json"), "[\(card("a.ckpt", "a"))]")
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
    let report = DTHImport.createIfMissing(sources)
    #expect(report.unsaved[.models]?.keys.sorted() == ["a.ckpt"])
  }

  @Test func completePrefersTheServerCardAndKeepsExisting() throws {
    try models("kept.ckpt", "seed.ckpt", "listed.ckpt", "x_lora_f16.ckpt")
    try put(folder.appendingPathComponent("custom.json"), "[\(card("kept.ckpt", "mine"))]")
    _ = DTHImport.createIfMissing(sources)
    try DTHImport.complete(
      folder: folder, files: ["kept.ckpt", "seed.ckpt", "listed.ckpt", "x_lora_f16.ckpt"],
      server: [
        .models: ["kept.ckpt": data("kept.ckpt", "server"), "seed.ckpt": data("seed.ckpt", "server"),
          "absent.ckpt": data("absent.ckpt", "server")],
        .loras: ["x_lora_f16.ckpt": data("x_lora_f16.ckpt", "server")],
      ],
      lists: ["seed.ckpt": data("seed.ckpt", "list"), "listed.ckpt": data("listed.ckpt", "list"),
        "x_lora_f16.ckpt": data("x_lora_f16.ckpt", "list")])
    #expect(try names(.models) == ["kept.ckpt": "mine", "seed.ckpt": "server", "listed.ckpt": "list"])
    #expect(try names(.loras) == ["x_lora_f16.ckpt": "server"])
    #expect(!FileManager.default.fileExists(atPath: marker.path))
  }

  @Test func completeWithoutListsKeepsTheMarker() throws {
    try models("listed.ckpt")
    _ = DTHImport.createIfMissing(sources)
    try DTHImport.complete(folder: folder, files: ["listed.ckpt"], server: [:], lists: [:])
    #expect(FileManager.default.fileExists(atPath: marker.path))
    try DTHImport.complete(
      folder: folder, files: ["listed.ckpt"], server: [:], lists: ["listed.ckpt": data("listed.ckpt", "list")])
    #expect(try names(.models) == ["listed.ckpt": "list"])
    #expect(!FileManager.default.fileExists(atPath: marker.path))
  }

  @Test func completeDoesNothingAfterTheFirstTime() throws {
    try models("new.ckpt")
    try put(folder.appendingPathComponent("DTH_models.json"), "[]")
    try DTHImport.complete(
      folder: folder, files: ["new.ckpt"], server: [.models: ["new.ckpt": data("new.ckpt", "s")]], lists: [:])
    #expect(try names(.models) == [:])
  }

  /// The server's decoder requires these fields and drops, without a word, a card that lacks one.
  @Test func theCardsGetTheFieldsTheServerRequires() throws {
    try models("a.ckpt", "listed.ckpt", "l_lora_f16.ckpt")
    try put(folder.appendingPathComponent("custom.json"), #"[{"file":"a.ckpt","version":"v1","upcast_attention":true,"default_scale":16}]"#)
    try put(folder.appendingPathComponent("custom_lora.json"), #"[{"file":"l_lora_f16.ckpt","version":"v1"}]"#)
    _ = DTHImport.createIfMissing(sources)
    try DTHImport.complete(
      folder: folder, files: ["listed.ckpt"], server: [:],
      lists: ["listed.ckpt": Data(#"{"file":"listed.ckpt","version":"v1"}"#.utf8)])
    func card(_ kind: DTHCardKind, _ file: String) throws -> [String: Any] {
      let data = try #require(try DTHCardsFile(folder: folder, kind: kind).read()?[file])
      return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
    let own = try card(.models, "a.ckpt")
    #expect(own["upcast_attention"] as? Bool == true && own["default_scale"] as? Int == 16)
    #expect(own["name"] as? String == "a.ckpt" && own["prefix"] as? String == "")
    let listed = try card(.models, "listed.ckpt")
    #expect(listed["upcast_attention"] as? Bool == false && listed["default_scale"] as? Int == 8)
    let lora = try card(.loras, "l_lora_f16.ckpt")
    #expect(lora["name"] as? String == "l_lora_f16.ckpt" && lora["prefix"] as? String == "")
    #expect(lora["upcast_attention"] == nil)
  }

  private func field(_ key: String, _ file: String) throws -> String? {
    let data = try #require(try DTHCardsFile(folder: folder, kind: .models).read()?[file])
    return (try JSONSerialization.jsonObject(with: data) as? [String: Any])?[key] as? String
  }

  @Test func aRecreatedFileDoesNotReopenTheOtherOne() throws {
    try models("a.ckpt", "l_lora_f16.ckpt")
    try put(folder.appendingPathComponent("DTH_models.json"), "[]")
    _ = DTHImport.createIfMissing(sources)
    try DTHImport.complete(
      folder: folder, files: ["a.ckpt", "l_lora_f16.ckpt"],
      server: [.models: ["a.ckpt": data("a.ckpt", "s")], .loras: ["l_lora_f16.ckpt": data("l_lora_f16.ckpt", "s")]],
      lists: ["a.ckpt": data("a.ckpt", "list")])
    #expect(try names(.models) == [:])
    #expect(try names(.loras) == ["l_lora_f16.ckpt": "s"])
  }

  @Test func anOriginalUnreadableAtTheFirstLaunchIsImportedLater() throws {
    try models("a.ckpt", "b.ckpt")
    let original = folder.appendingPathComponent("custom.json")
    try put(original, "{")
    try cache("custom-models.json", [("a.ckpt", "cache")])
    _ = DTHImport.createIfMissing(sources)
    try DTHImport.complete(folder: folder, files: ["b.ckpt"], server: [:], lists: ["b.ckpt": data("b.ckpt", "list")])
    #expect(DTHImport.createIfMissing(sources).unreadable.map(\.lastPathComponent) == ["custom.json"])
    try put(original, "[\(card("a.ckpt", "mine")),\(card("b.ckpt", "mine"))]")
    #expect(DTHImport.createIfMissing(sources) == DTHImportReport())
    #expect(try names(.models) == ["a.ckpt": "mine", "b.ckpt": "mine"])
    // Once read, the original is not opened again.
    try put(original, "[\(card("a.ckpt", "later"))]")
    _ = DTHImport.createIfMissing(sources)
    #expect(try names(.models) == ["a.ckpt": "mine", "b.ckpt": "mine"])
    #expect(!FileManager.default.fileExists(atPath: marker.path))
  }

  /// A copy of the server's own card must not outlive a server that describes the model better.
  @Test func serverCardsAreMarkedAndFollowTheServer() throws {
    try models("seed.ckpt", "listed.ckpt")
    _ = DTHImport.createIfMissing(sources)
    try DTHImport.complete(
      folder: folder, files: ["seed.ckpt", "listed.ckpt"], server: [.models: ["seed.ckpt": data("seed.ckpt", "old")]],
      lists: ["listed.ckpt": data("listed.ckpt", "list")])
    #expect(try field("dth_source", "seed.ckpt") == "server")
    #expect(try field("dth_source", "listed.ckpt") == nil)
    try DTHImport.refresh(
      folder: folder,
      server: [.models: ["seed.ckpt": data("seed.ckpt", "new"), "listed.ckpt": data("listed.ckpt", "new")]])
    #expect(try names(.models) == ["seed.ckpt": "new", "listed.ckpt": "list"])
    #expect(try field("dth_source", "seed.ckpt") == "server")
  }
}
