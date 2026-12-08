import DrawThingsClient
import Foundation
import HubKit
import Testing

@testable import DTBridge

// Starts a real server on a temporary folder with fake model files and asks what it knows.
// `DTHUB_SERVER_BIN=/path/gRPCServerCLI swift test --filter DTHServerTests`
// `DTHUB_DTH_SAMPLE=/path/DTH_models.json` also checks that no card of that file is dropped.
private let serverBinary = ProcessInfo.processInfo.environment["DTHUB_SERVER_BIN"]
private let sampleCards = ProcessInfo.processInfo.environment["DTHUB_DTH_SAMPLE"]

@Suite(.serialized, .enabled(if: serverBinary != nil))
struct DTHServerTests {
  private static let port = 7899

  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dth-server-\(UUID().uuidString)", isDirectory: true)

  private func put(_ name: String, _ text: String = "x") throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: folder.appendingPathComponent(name))
  }

  private func model(_ file: String) -> String {
    #"{"name":"\#(file)","file":"\#(file)","prefix":"","version":"v1","default_scale":8,"upcast_attention":false,"text_encoder":"te.ckpt","autoencoder":"vae.ckpt"}"#
  }

  private func lora(_ file: String) -> String { #"{"name":"\#(file)","file":"\#(file)","prefix":"","version":"v1"}"# }

  private func withServer<T>(home: URL? = nil, _ body: () async throws -> T) async throws -> T {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: serverBinary!)
    process.arguments = [folder.path, "--address", "127.0.0.1", "--port", String(Self.port), "--model-browser"]
    if let home {
      process.environment = ProcessInfo.processInfo.environment.merging(["CFFIXED_USER_HOME": home.path]) { $1 }
    }
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    // Not `waitUntilExit()`: on a Swift concurrency thread it can miss the exit and never return.
    let (exited, exit) = AsyncStream.makeStream(of: Void.self)
    process.terminationHandler = { _ in exit.finish() }
    try process.run()
    let result: Result<T, any Error>
    do { result = .success(try await body()) } catch { result = .failure(error) }
    process.terminate()
    for await _ in exited {}
    try? FileManager.default.removeItem(at: folder)
    return try result.get()
  }

  private func echo() async throws -> EchoReply {
    var last: (any Error)?
    for _ in 0..<60 {
      let service = DrawThingsService(
        endpoint: ServerEndpoint(host: "127.0.0.1", port: Self.port),
        options: ConnectionOptions(security: .tls(), requestTimeout: .seconds(5)))
      do {
        let reply = try await service.echo(name: "DTH test")
        await service.shutdown()
        return reply
      } catch {
        last = error
        await service.shutdown()
        try await Task.sleep(for: .milliseconds(500))
      }
    }
    throw last!
  }

  private func described(_ data: Data) -> Set<String> { Set(LiveModelList.parse(data).keys) }

  @Test func updateAddsTheServersCardBeforeTheLists() async throws {
    let built = "z_image_turbo_1.0_q8p.ckpt"
    for file in [built, "qwen_3_vl_4b_instruct_q8p.ckpt", "flux_1_vae_f16.ckpt", "listed.ckpt"] { try put(file) }
    try put("DTH_models.json", "[]")
    let published = #"[{"file":"\#(built)","name":"From the list"},{"file":"listed.ckpt","name":"Listed"}]"#
    let list = LiveModelList(
      cacheURL: folder.appendingPathComponent("list-cache.json"), download: { _ in Data(published.utf8) })
    let sources = DTHSources(
      folder: folder, appFolder: folder.appendingPathComponent("app"), supportFolder: folder.appendingPathComponent("support"))
    try await withServer {
      _ = try await echo()
      let backend = DrawThingsBackend(
        host: "127.0.0.1", port: Self.port, useTLS: true, sharedSecret: nil, communityModels: list) {}
      let outcome = try await backend.updateCards(.models, sources: sources)
      await backend.shutdown()
      #expect(outcome.added == 2)
      let cards = try DTHCardsFile(folder: folder, kind: .models).read() ?? [:]
      func card(_ file: String) -> [String: Any] {
        cards[file].flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
      }
      #expect(card(built)["dth_source"] as? String == "server")
      #expect(card(built)["name"] as? String != "From the list")
      #expect(card("listed.ckpt")["name"] as? String == "Listed")
    }
  }

  /// The server's models folder is the one it is given: the Documents folder is never listed nor created, so macOS
  /// has nothing to ask the user about.
  @Test func theServerStaysOutOfTheDocumentsFolder() async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("dth-home-\(UUID().uuidString)", isDirectory: true)
    let models = home.appendingPathComponent("Documents/Models", isDirectory: true)
    try FileManager.default.createDirectory(at: models, withIntermediateDirectories: true)
    try Data("x".utf8).write(to: models.appendingPathComponent("stray.ckpt"))
    defer { try? FileManager.default.removeItem(at: home) }
    try put("here.ckpt")
    let reply = try await withServer(home: home) { try await echo() }
    #expect(reply.files.filter { $0 == "here.ckpt" }.count == 1)
    #expect(!reply.files.contains("stray.ckpt"))
  }

  @Test func theServerMakesNoDocumentsFolder() async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("dth-home-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    try writeBothLists(dth: true)
    _ = try await withServer(home: home) { try await echo() }
    #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent("Documents").path))
  }

  private func writeBothLists(dth: Bool) throws {
    for file in ["te.ckpt", "vae.ckpt", "only_custom.ckpt", "only_custom_lora_f16.ckpt"] { try put(file) }
    try put("custom.json", "[\(model("only_custom.ckpt"))]")
    try put("custom_lora.json", "[\(lora("only_custom_lora_f16.ckpt"))]")
    guard dth else { return }
    for file in ["only_dth.ckpt", "only_dth_lora_f16.ckpt"] { try put(file) }
    try put("DTH_models.json", "[\(model("only_dth.ckpt"))]")
    try put("DTH_loras.json", "[\(lora("only_dth_lora_f16.ckpt"))]")
  }

  @Test func serverReadsOnlyTheDTHFiles() async throws {
    try writeBothLists(dth: true)
    let reply = try await withServer { try await echo() }
    #expect(described(reply.override.models).contains("only_dth.ckpt"))
    #expect(!described(reply.override.models).contains("only_custom.ckpt"))
    #expect(described(reply.override.loras).contains("only_dth_lora_f16.ckpt"))
    #expect(!described(reply.override.loras).contains("only_custom_lora_f16.ckpt"))
  }

  @Test func withoutDTHFilesOnlyTheBuiltInModelsAreKnown() async throws {
    try writeBothLists(dth: false)
    let reply = try await withServer { try await echo() }
    #expect(!described(reply.override.models).contains("only_custom.ckpt"))
    #expect(!described(reply.override.loras).contains("only_custom_lora_f16.ckpt"))
  }

  /// A card DT Hub copied from the server gives way to the server's built-in one; any other card replaces it.
  @Test func aCopyOfTheServersCardNeverCoversTheBuiltIn() async throws {
    let copied = "z_image_turbo_1.0_q8p.ckpt", own = "z_image_turbo_1.0_q6p.ckpt"
    for file in ["te.ckpt", "vae.ckpt", "qwen_3_vl_4b_instruct_q8p.ckpt", "flux_1_vae_f16.ckpt", copied, own] {
      try put(file)
    }
    func stale(_ file: String, _ extra: String) -> String {
      model(file).replacingOccurrences(of: #""name":"\#(file)""#, with: #""name":"mine"\#(extra)"#)
    }
    try put("DTH_models.json", "[\(stale(copied, #","dth_source":"server""#)),\(stale(own, ""))]")
    let reply = try await withServer { try await echo() }
    let cards = LiveModelList.parse(reply.override.models)
    func name(_ file: String) throws -> String? {
      (try JSONSerialization.jsonObject(with: try #require(cards[file])) as? [String: Any])?["name"] as? String
    }
    #expect(try name(copied) == "Z Image Turbo 1.0")
    #expect(try name(own) == "mine")
  }

  /// The engine looks for any file in `~/Documents/Models` first: the cards come only from the models folder.
  @Test(arguments: [true, false])
  func cardsElsewhereAreIgnored(folderHasItsOwn: Bool) async throws {
    for file in ["te.ckpt", "vae.ckpt", "only_dth.ckpt", "elsewhere.ckpt"] { try put(file) }
    if folderHasItsOwn { try put("DTH_models.json", "[\(model("only_dth.ckpt"))]") }
    let home = folder.appendingPathComponent("home", isDirectory: true)
    let documents = home.appendingPathComponent("Documents/Models", isDirectory: true)
    try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
    try Data("[\(model("elsewhere.ckpt"))]".utf8).write(to: documents.appendingPathComponent("DTH_models.json"))
    let reply = try await withServer(home: home) { try await echo() }
    #expect(!described(reply.override.models).contains("elsewhere.ckpt"))
    #expect(described(reply.override.models).contains("only_dth.ckpt") == folderHasItsOwn)
  }

  /// The whole first launch against the server: import, then completion with the server's answer.
  @Test func theBackendCompletesTheCardsAtTheFirstLaunch() async throws {
    try writeBothLists(dth: false)
    let sources = DTHSources(
      folder: folder, appFolder: folder.appendingPathComponent("no-app"), supportFolder: folder.appendingPathComponent("no-support"))
    #expect(DTHImport.createIfMissing(sources) == DTHImportReport())
    let (catalog, cards) = try await withServer {
      _ = try await echo()
      let backend = DrawThingsBackend(
        host: "127.0.0.1", port: Self.port, useTLS: true, sharedSecret: nil, localCards: LocalCards(folder: folder)) {}
      let catalog = try await backend.fetchCatalog()
      return (catalog, LocalCards(folder: folder).cards(.models))
    }
    #expect(cards["only_custom.ckpt"] != nil)
    #expect(catalog.models.contains { $0.file == "only_custom.ckpt" && $0.name == "only_custom.ckpt" })
  }

  /// The copies are brought up to date at every catalog: with the same server, nothing must be rewritten.
  @Test func theSameServerLeavesItsCopiesAlone() async throws {
    let builtIn = "z_image_1.0_q8p.ckpt"
    for file in [builtIn, "qwen_3_vl_4b_instruct_q8p.ckpt", "flux_1_vae_f16.ckpt"] { try put(file) }
    let sources = DTHSources(
      folder: folder, appFolder: folder.appendingPathComponent("no-app"), supportFolder: folder.appendingPathComponent("no-support"))
    _ = DTHImport.createIfMissing(sources)
    let url = DTHCardsFile(folder: folder, kind: .models).url
    let (first, second) = try await withServer {
      _ = try await echo()
      let backend = DrawThingsBackend(
        host: "127.0.0.1", port: Self.port, useTLS: true, sharedSecret: nil, localCards: LocalCards(folder: folder)) {}
      _ = try await backend.fetchCatalog()
      let first = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int
      #expect(LocalCards(folder: folder).cards(.models)[builtIn] != nil)
      _ = try await backend.fetchCatalog()
      return (first, try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int)
    }
    #expect(first == second)
  }

  @Test(.enabled(if: sampleCards != nil))
  func everyCardOfASampleIsAccepted() async throws {
    let data = try Data(contentsOf: URL(fileURLWithPath: sampleCards!))
    let cards = LiveModelList.parse(data)
    func files(_ value: Any) -> [String] {
      switch value {
      case let text as String: text.hasSuffix(".ckpt") && !text.contains("/") ? [text] : []
      case let list as [Any]: list.flatMap(files)
      case let object as [String: Any]: object.values.flatMap(files)
      default: []
      }
    }
    for file in Set(files(try JSONSerialization.jsonObject(with: data))) { try put(file) }
    try put("DTH_models.json", String(decoding: data, as: UTF8.self))
    let reply = try await withServer { try await echo() }
    let missing = Set(cards.keys).subtracting(described(reply.override.models))
    #expect(missing.isEmpty, "dropped by the server: \(missing.sorted())")
  }
}
