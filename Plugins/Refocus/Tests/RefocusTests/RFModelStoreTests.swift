import CryptoKit
import Foundation
import Testing

@testable import Refocus

/// Writes known bytes instead of going to the network; can wait at a gate or fail on a file.
final class FakeDownloader: RFFileDownloading, @unchecked Sendable {
  var contents: [String: Data] = [:]
  var failOn: String?
  var gate: AsyncGate?
  private let lock = NSLock()
  private var _calls: [String] = []
  private var _urls: [URL] = []
  var calls: [String] { lock.withLock { _calls } }
  /// The whole address of each file asked for.
  var urls: [URL] { lock.withLock { _urls } }

  func download(_ url: URL, to file: URL, progress: @Sendable (Int64) -> Void) async throws {
    lock.withLock {
      _calls.append(url.lastPathComponent)
      _urls.append(url)
    }
    if let gate { await gate.wait() }
    try Task.checkCancellation()
    if failOn == url.lastPathComponent { throw RFModelError.network("boom") }
    let data = contents[url.lastPathComponent] ?? Data()
    progress(Int64(data.count / 2))
    try data.write(to: file)
    progress(Int64(data.count))
  }
}

/// Holds a download until the test lets it go.
actor AsyncGate {
  private var open = false
  private var waiters: [CheckedContinuation<Void, Never>] = []
  func wait() async {
    if open { return }
    await withCheckedContinuation { waiters.append($0) }
  }
  func release() {
    open = true
    waiters.forEach { $0.resume() }
    waiters = []
  }
}

@Suite("RFModelStore")
struct RFModelStoreTests {
  let manifestData = Data(#"{"a":1}"#.utf8)
  let weightData = Data(repeating: 9, count: 5000)

  private func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

  private func files(weightSum: String? = nil, weightSize: Int64? = nil) -> [RFModelFile] {
    [
      RFModelFile(path: "M.mlpackage/Manifest.json", size: Int64(manifestData.count), sha256: nil),
      RFModelFile(
        path: "M.mlpackage/Data/weight.bin", size: weightSize ?? Int64(weightData.count),
        sha256: weightSum ?? hex(weightData)),
    ]
  }

  private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("dpm-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func downloader() -> FakeDownloader {
    let d = FakeDownloader()
    d.contents = ["Manifest.json": manifestData, "weight.bin": weightData]
    return d
  }

  /// A "compile" that copies the package to a folder with a marker, and a "validate" that looks for the marker.
  private func store(
    _ folder: URL, files: [RFModelFile], downloader: any RFFileDownloading, compileFails: Bool = false,
    opens: Bool = true
  ) -> RFModelStore {
    RFModelStore(
      folder: folder, files: files, packageName: "M.mlpackage", downloader: downloader,
      compile: { package in
        if compileFails { throw RFModelError.compileFailed }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("c-\(UUID().uuidString).mlmodelc")
        try FileManager.default.copyItem(at: package, to: out)
        try Data("ok".utf8).write(to: out.appendingPathComponent("marker"))
        return out
      },
      validate: { opens && FileManager.default.fileExists(atPath: $0.appendingPathComponent("marker").path) })
  }

  private func leftovers(_ folder: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(".download-") }
  }

  @Test func installDownloadsVerifiesCompilesAndMoves() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = store(folder, files: files(), downloader: downloader())
    #expect(!store.isPresent())
    try await store.install { _ in }
    #expect(store.isPresent())
    #expect(FileManager.default.fileExists(atPath: store.compiledURL.path))
    #expect(!FileManager.default.fileExists(atPath: store.packageURL.path), "only the compiled model is kept")
    #expect(leftovers(folder).isEmpty)
  }

  @Test func progressGoesFromZeroToOne() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let seen = LockedValue<[Double]>([])
    try await store(folder, files: files(), downloader: downloader()).install { value in seen.update { $0.append(value) } }
    let values = seen.value
    #expect(values.first == 0 && values.last == 1)
    #expect(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
  }

  @Test func aWrongSizeFailsAndLeavesNothing() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = store(folder, files: files(weightSize: 4999), downloader: downloader())
    await #expect(throws: RFModelError.wrongSize("M.mlpackage/Data/weight.bin")) { try await store.install { _ in } }
    #expect(!store.isPresent() && leftovers(folder).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: store.packageURL.path))
  }

  @Test func aWrongChecksumFailsAndLeavesNothing() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = store(folder, files: files(weightSum: String(repeating: "0", count: 64)), downloader: downloader())
    await #expect(throws: RFModelError.wrongChecksum("M.mlpackage/Data/weight.bin")) { try await store.install { _ in } }
    #expect(!store.isPresent() && leftovers(folder).isEmpty)
  }

  @Test func aDownloadErrorLeavesNothing() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let d = downloader()
    d.failOn = "weight.bin"
    let store = store(folder, files: files(), downloader: d)
    await #expect(throws: RFModelError.network("boom")) { try await store.install { _ in } }
    #expect(!store.isPresent() && leftovers(folder).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: store.packageURL.path))
  }

  @Test func aCompileFailureLeavesNothing() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = store(folder, files: files(), downloader: downloader(), compileFails: true)
    await #expect(throws: RFModelError.compileFailed) { try await store.install { _ in } }
    #expect(!store.isPresent() && leftovers(folder).isEmpty)
  }

  @Test func cancellingLeavesNothing() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let d = downloader()
    let gate = AsyncGate()
    d.gate = gate
    let store = store(folder, files: files(), downloader: d)
    let task = Task { try await store.install { _ in } }
    while d.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    task.cancel()
    await gate.release()
    await #expect(throws: RFModelError.cancelled) { try await task.value }
    #expect(!store.isPresent() && leftovers(folder).isEmpty)
  }

  @Test func aModelThatDoesNotOpenIsNotPresent() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let good = store(folder, files: files(), downloader: downloader())
    try await good.install { _ in }
    let damaged = store(folder, files: files(), downloader: downloader(), opens: false)
    #expect(FileManager.default.fileExists(atPath: damaged.compiledURL.path))
    #expect(!damaged.isPresent())
  }

  @Test func reinstallingReplacesADamagedModel() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = store(folder, files: files(), downloader: downloader())
    try await store.install { _ in }
    try Data().write(to: store.compiledURL.appendingPathComponent("marker"))
    try FileManager.default.removeItem(at: store.compiledURL.appendingPathComponent("marker"))
    #expect(!store.isPresent())
    try await store.install { _ in }
    #expect(store.isPresent())
  }

  @Test func aSecondInstallWhileOneRunsIsRefused() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let d = downloader()
    let gate = AsyncGate()
    d.gate = gate
    let store = store(folder, files: files(), downloader: d)
    let first = Task { try await store.install { _ in } }
    while d.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    await #expect(throws: RFModelError.busy) { try await store.install { _ in } }
    #expect(d.calls.count == 1)
    await gate.release()
    try await first.value
    #expect(store.isPresent())
  }

  @Test func cleanUpLeftoversRemovesTemporaryFolders() throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let old = folder.appendingPathComponent(".download-old")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    let keep = folder.appendingPathComponent("keep")
    try FileManager.default.createDirectory(at: keep, withIntermediateDirectories: true)
    store(folder, files: files(), downloader: downloader()).cleanUpLeftovers()
    #expect(!FileManager.default.fileExists(atPath: old.path))
    #expect(FileManager.default.fileExists(atPath: keep.path))
  }

  /// A folder with the package as it would be on disk after a download (a model someone made by hand).
  private func localSource(weightData override: Data? = nil, skipWeight: Bool = false) throws -> URL {
    let root = try folder()
    let package = root.appendingPathComponent("M.mlpackage")
    try FileManager.default.createDirectory(at: package.appendingPathComponent("Data"), withIntermediateDirectories: true)
    try manifestData.write(to: package.appendingPathComponent("Manifest.json"))
    if !skipWeight { try (override ?? weightData).write(to: package.appendingPathComponent("Data/weight.bin")) }
    return root
  }

  @Test func aLocalPackageIsCheckedCompiledAndCopiedAndTheOriginalStays() async throws {
    let target = try folder(), source = try localSource()
    defer { for url in [target, source] { try? FileManager.default.removeItem(at: url) } }
    let store = store(target, files: files(), downloader: downloader())
    try await store.installLocalPackage(from: source)
    #expect(store.isPresent())
    #expect(FileManager.default.fileExists(atPath: source.appendingPathComponent("M.mlpackage/Manifest.json").path))
    #expect(leftovers(target).isEmpty)
  }

  @Test func aLocalPackageWithAMissingFileFailsAndLeavesNothing() async throws {
    let target = try folder(), source = try localSource(skipWeight: true)
    defer { for url in [target, source] { try? FileManager.default.removeItem(at: url) } }
    let store = store(target, files: files(), downloader: downloader())
    await #expect(throws: RFModelError.wrongSize("M.mlpackage/Data/weight.bin")) {
      try await store.installLocalPackage(from: source)
    }
    #expect(!store.isPresent() && leftovers(target).isEmpty)
  }

  @Test func aLocalPackageWithAWrongChecksumIsRefused() async throws {
    let target = try folder(), source = try localSource(weightData: Data(repeating: 1, count: 5000))
    defer { for url in [target, source] { try? FileManager.default.removeItem(at: url) } }
    let store = store(target, files: files(), downloader: downloader())
    await #expect(throws: RFModelError.wrongChecksum("M.mlpackage/Data/weight.bin")) {
      try await store.installLocalPackage(from: source)
    }
    #expect(!store.isPresent() && leftovers(target).isEmpty)
  }

  @Test func theAssetNameIsWhatIsAskedForWhenItDiffersFromThePath() async throws {
    let target = try folder()
    defer { try? FileManager.default.removeItem(at: target) }
    let d = downloader()
    d.contents = ["Flat-Manifest.json": manifestData]
    let flat = [RFModelFile(path: "M.mlpackage/Manifest.json", asset: "Flat-Manifest.json", size: Int64(manifestData.count), sha256: nil)]
    try await store(target, files: flat, downloader: d).install { _ in }
    #expect(d.calls == ["Flat-Manifest.json"])
  }

  @Test func theRealManifestIsTheOneOfTheConvertedModel() {
    let all = RFModelManifest.depthAnything3
    #expect(all.map(\.size) == [617, 1_517_182, 703_666_240])
    #expect(all.allSatisfy { $0.sha256?.count == 64 })
    #expect(all.last?.sha256 == "4b91a545bab1327c07e04e2c9b7cbde23d42ddffb488932c07590d7a7a20e269")
    #expect(all.allSatisfy { $0.path.hasPrefix("DepthAnything3MonoLargeF16.mlpackage/") })
    #expect(all.map(\.asset) == [
      "DepthAnything3MonoLargeF16-Manifest.json", "DepthAnything3MonoLargeF16-model.mlmodel",
      "DepthAnything3MonoLargeF16-weight.bin",
    ])
    #expect(RFModelManifest.baseURL.absoluteString == "https://github.com/EXistenz-78/dt-hub/releases/download/depth-anything-3-mono-large-coreml/")
    #expect(RFModelStore().files == all)
    for file in all { #expect(RFHosts.isAllowed(RFModelManifest.baseURL.appendingPathComponent(file.asset ?? file.path))) }
  }

  @Test func theModelsLiveInTheHelpersFolder() {
    #expect(RFModelStore.defaultFolder.path.hasSuffix("DT Hub/Data/Helpers"))
    #expect(RFModelStore().folder == RFModelStore.defaultFolder)
  }

  @Test func aDownloadUnderWayInThisAppIsNotALeftover() throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let running = folder.appendingPathComponent(".download-\(ProcessInfo.processInfo.processIdentifier)-x")
    let dead = folder.appendingPathComponent(".download-1-x")
    for url in [running, dead] { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    store(folder, files: files(), downloader: downloader()).cleanUpLeftovers()
    #expect(FileManager.default.fileExists(atPath: running.path), "another plug-in sharing the folder may be on it")
    #expect(!FileManager.default.fileExists(atPath: dead.path))
  }

  @Test func theTemporaryFolderOfADownloadNamesThisApp() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let d = downloader()
    let gate = AsyncGate()
    d.gate = gate
    let store = store(folder, files: files(), downloader: d)
    let task = Task { try await store.install { _ in } }
    while d.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    #expect(leftovers(folder).allSatisfy { $0.hasPrefix(".download-\(ProcessInfo.processInfo.processIdentifier)-") })
    #expect(leftovers(folder).count == 1)
    await gate.release()
    try await task.value
  }

  @Test func aPackagePutInTheModelsFolderIsRemovedOnceCompiled() async throws {
    let source = try localSource()
    defer { try? FileManager.default.removeItem(at: source) }
    let store = store(source, files: files(), downloader: downloader())
    await store.prepareOnDisk()
    #expect(store.isPresent())
    #expect(!FileManager.default.fileExists(atPath: store.packageURL.path))
  }

  @Test func aPackageBesideItsCompiledModelIsRemoved() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let good = store(folder, files: files(), downloader: downloader())
    try await good.install { _ in }
    try FileManager.default.createDirectory(at: good.packageURL, withIntermediateDirectories: true)
    await store(folder, files: files(), downloader: downloader(), opens: false).prepareOnDisk()
    #expect(FileManager.default.fileExists(atPath: good.packageURL.path), "kept while the compiled one does not open")
    await good.prepareOnDisk()
    #expect(!FileManager.default.fileExists(atPath: good.packageURL.path))
    #expect(good.isPresent())
  }

  /// Refocus and Depth & Pose are independent plug-ins that share one copy of the model: it must be the same files, under
  /// the same names, in the same folder (the values below are those of Depth & Pose's `DPModelManifest`).
  @Test func theModelIsTheSameAsDepthAndPoses() {
    #expect(RFModelManifest.packageName == "DepthAnything3MonoLargeF16.mlpackage")
    let store = RFModelStore()
    #expect(store.compiledURL.lastPathComponent == "DepthAnything3MonoLargeF16.mlmodelc")
    #expect(store.compiledURL.deletingLastPathComponent().path.hasSuffix("/DT Hub/Data/Helpers"))
    #expect(
      RFModelManifest.depthAnything3.map(\.sha256) == [
        "c899c48beca841be10cd93d3eab5e0b0daed00bc9861fcc91ce22b98011a7def",
        "6cb023452fceb29f3183525bac0a8f9130d2faf26de4cc84dc1f693e7b4f2673",
        "4b91a545bab1327c07e04e2c9b7cbde23d42ddffb488932c07590d7a7a20e269",
      ])
  }

  @Test func theMoGeModelIsTheSameAsDepthAndPoses() {
    #expect(RFModelManifest.moge3PackageName == "MoGe3ViTLF16.mlpackage")
    #expect(
      RFModelManifest.moge3BaseURL.absoluteString
        == "https://github.com/EXistenz-78/dt-hub/releases/download/moge-3-vitl-coreml/")
    #expect(RFModelManifest.moge3.map(\.size) == [617, 1_184_191, 695_803_264])
    #expect(
      RFModelManifest.moge3.map(\.sha256) == [
        "ee2e41d99300769553a80ecce2738ec81fb34e8f9aa2bf646d36d99770450a87",
        "75b8784a2e5d57c38dc558eef9aea09eef474d2b2232662a19062cfb797e5c53",
        "0ee22626e3338c7f0655c806dac9a77b150b69b74b3a1897b1efd6fd7a47f8c7",
      ])
    let store = RFModelStore(files: RFModelManifest.moge3, packageName: RFModelManifest.moge3PackageName, baseURL: RFModelManifest.moge3BaseURL)
    #expect(store.compiledURL.lastPathComponent == "MoGe3ViTLF16.mlmodelc")
  }

  /// The folder is shared: cleaning up must leave the other plug-in's models alone.
  @Test func cleanUpLeavesOtherModelsAlone() throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    for name in ["MoGe3ViTLF16.mlmodelc", "DWPoseL384F16.mlmodelc", "MoGe3ViTLF16.mlpackage"] {
      try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
    }
    store(folder, files: files(), downloader: downloader()).cleanUpLeftovers()
    for name in ["MoGe3ViTLF16.mlmodelc", "DWPoseL384F16.mlmodelc", "MoGe3ViTLF16.mlpackage"] {
      #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path), "\(name)")
    }
  }
}
