import CryptoKit
import Foundation
import Testing

@testable import DepthPose

/// Writes known bytes instead of going to the network; can wait at a gate or fail on a file.
final class FakeDownloader: DPFileDownloading, @unchecked Sendable {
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
    if failOn == url.lastPathComponent { throw DPModelError.network("boom") }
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

@Suite("DPModelStore")
struct DPModelStoreTests {
  let manifestData = Data(#"{"a":1}"#.utf8)
  let weightData = Data(repeating: 9, count: 5000)

  private func hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

  private func files(weightSum: String? = nil, weightSize: Int64? = nil) -> [DPModelFile] {
    [
      DPModelFile(path: "M.mlpackage/Manifest.json", size: Int64(manifestData.count), sha256: nil),
      DPModelFile(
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
    _ folder: URL, files: [DPModelFile], downloader: any DPFileDownloading, compileFails: Bool = false,
    opens: Bool = true
  ) -> DPModelStore {
    DPModelStore(
      folder: folder, files: files, packageName: "M.mlpackage", downloader: downloader,
      compile: { package in
        if compileFails { throw DPModelError.compileFailed }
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
    await #expect(throws: DPModelError.wrongSize("M.mlpackage/Data/weight.bin")) { try await store.install { _ in } }
    #expect(!store.isPresent() && leftovers(folder).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: store.packageURL.path))
  }

  @Test func aWrongChecksumFailsAndLeavesNothing() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = store(folder, files: files(weightSum: String(repeating: "0", count: 64)), downloader: downloader())
    await #expect(throws: DPModelError.wrongChecksum("M.mlpackage/Data/weight.bin")) { try await store.install { _ in } }
    #expect(!store.isPresent() && leftovers(folder).isEmpty)
  }

  @Test func aDownloadErrorLeavesNothing() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let d = downloader()
    d.failOn = "weight.bin"
    let store = store(folder, files: files(), downloader: d)
    await #expect(throws: DPModelError.network("boom")) { try await store.install { _ in } }
    #expect(!store.isPresent() && leftovers(folder).isEmpty)
    #expect(!FileManager.default.fileExists(atPath: store.packageURL.path))
  }

  @Test func aCompileFailureLeavesNothing() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = store(folder, files: files(), downloader: downloader(), compileFails: true)
    await #expect(throws: DPModelError.compileFailed) { try await store.install { _ in } }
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
    await #expect(throws: DPModelError.cancelled) { try await task.value }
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
    await #expect(throws: DPModelError.busy) { try await store.install { _ in } }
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
    await #expect(throws: DPModelError.wrongSize("M.mlpackage/Data/weight.bin")) {
      try await store.installLocalPackage(from: source)
    }
    #expect(!store.isPresent() && leftovers(target).isEmpty)
  }

  @Test func aLocalPackageWithAWrongChecksumIsRefused() async throws {
    let target = try folder(), source = try localSource(weightData: Data(repeating: 1, count: 5000))
    defer { for url in [target, source] { try? FileManager.default.removeItem(at: url) } }
    let store = store(target, files: files(), downloader: downloader())
    await #expect(throws: DPModelError.wrongChecksum("M.mlpackage/Data/weight.bin")) {
      try await store.installLocalPackage(from: source)
    }
    #expect(!store.isPresent() && leftovers(target).isEmpty)
  }

  @Test func theAssetNameIsWhatIsAskedForWhenItDiffersFromThePath() async throws {
    let target = try folder()
    defer { try? FileManager.default.removeItem(at: target) }
    let d = downloader()
    d.contents = ["Flat-Manifest.json": manifestData]
    let flat = [DPModelFile(path: "M.mlpackage/Manifest.json", asset: "Flat-Manifest.json", size: Int64(manifestData.count), sha256: nil)]
    try await store(target, files: flat, downloader: d).install { _ in }
    #expect(d.calls == ["Flat-Manifest.json"])
  }

  @Test func theRealManifestIsTheOneOfTheConvertedModel() {
    let all = DPModelManifest.depthAnything3
    #expect(all.map(\.size) == [617, 1_517_182, 703_666_240])
    #expect(all.allSatisfy { $0.sha256?.count == 64 })
    #expect(all.last?.sha256 == "4b91a545bab1327c07e04e2c9b7cbde23d42ddffb488932c07590d7a7a20e269")
    #expect(all.allSatisfy { $0.path.hasPrefix("DepthAnything3MonoLargeF16.mlpackage/") })
    #expect(all.map(\.asset) == [
      "DepthAnything3MonoLargeF16-Manifest.json", "DepthAnything3MonoLargeF16-model.mlmodel",
      "DepthAnything3MonoLargeF16-weight.bin",
    ])
    #expect(DPModelManifest.baseURL.absoluteString == "https://github.com/EXistenz-78/dt-hub/releases/download/depth-anything-3-mono-large-coreml/")
    #expect(DPModelManifest.previousPackageName == "DepthAnythingV2BaseF16.mlpackage", "what 1.2 downloaded")
    #expect(DPModelStore().previousPackageName == DPModelManifest.previousPackageName)
    #expect(DPModelStore().files == all)
    for file in all { #expect(DPHosts.isAllowed(DPModelManifest.baseURL.appendingPathComponent(file.asset ?? file.path))) }
  }

  @Test func theDWPoseManifestIsTheOneOfTheConvertedModel() {
    let all = DPModelManifest.dwposeLF16
    #expect(all.map(\.size) == [617, 139_633, 67_199_424])
    #expect(all.allSatisfy { $0.sha256?.count == 64 })
    #expect(all.last?.sha256 == "64691178575c974d0e5ccb59051a385546a54b78f3d42d63786ccca067d15810")
    #expect(all.first?.sha256 == "65bf603ed9d11c56f9d3209178a6032bff2eeb385a4cb938135d2fefff5ba4be")
    #expect(all[1].sha256 == "f9d97464e6b77682de65fe3bfaba34fab7562d0ac0494c2bde33c9a461c8a7a5")
    #expect(DPModelManifest.dwposeLPackageName == "DWPoseL384F16.mlpackage")
    #expect(all.allSatisfy { $0.path.hasPrefix("DWPoseL384F16.mlpackage/") })
    #expect(all.map(\.path) == [
      "DWPoseL384F16.mlpackage/Manifest.json", "DWPoseL384F16.mlpackage/Data/com.apple.CoreML/model.mlmodel",
      "DWPoseL384F16.mlpackage/Data/com.apple.CoreML/weights/weight.bin",
    ])
    #expect(all.map(\.asset) == ["DWPoseL384F16-Manifest.json", "DWPoseL384F16-model.mlmodel", "DWPoseL384F16-weight.bin"])
    #expect(DPModelManifest.dwposeLBaseURL.absoluteString == "https://github.com/EXistenz-78/dt-hub/releases/download/dwpose-l-coreml/")
    for file in all { #expect(DPHosts.isAllowed(DPModelManifest.dwposeLBaseURL.appendingPathComponent(file.asset ?? file.path))) }
  }

  @Test func aStoreAsksForTheFilesUnderItsOwnBaseURL() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let own = URL(string: "https://github.com/EXistenz-78/dt-hub/releases/download/some-other-tag/")!
    let d = downloader()
    d.contents = ["Flat-Manifest.json": manifestData]
    let flat = [DPModelFile(path: "M.mlpackage/Manifest.json", asset: "Flat-Manifest.json", size: Int64(manifestData.count), sha256: nil)]
    let withBase = DPModelStore(
      folder: folder, files: flat, packageName: "M.mlpackage", baseURL: own, downloader: d,
      compile: { package in
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("c-\(UUID().uuidString).mlmodelc")
        try FileManager.default.copyItem(at: package, to: out)
        return out
      }, validate: { _ in true })
    try await withBase.install { _ in }
    #expect(d.urls.map(\.absoluteString) == [own.absoluteString + "Flat-Manifest.json"])
    // Without a base address of its own, a store asks the depth model's release (the older tests rely on it).
    let other = downloader()
    other.contents = ["Flat-Manifest.json": manifestData]
    let defaults = DPModelStore(
      folder: try self.folder(), files: flat, packageName: "M.mlpackage", downloader: other,
      compile: { package in
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("c-\(UUID().uuidString).mlmodelc")
        try FileManager.default.copyItem(at: package, to: out)
        return out
      }, validate: { _ in true })
    try await defaults.install { _ in }
    #expect(other.urls.first?.absoluteString.hasPrefix(DPModelManifest.baseURL.absoluteString) == true)
  }

  @Test func theNormalModelManifestNamesThreeFilesOfOnePackage() {
    let files = DPModelManifest.moge3ViTLF16
    #expect(files.count == 3)
    #expect(DPModelManifest.moge3PackageName == "MoGe3ViTLF16.mlpackage")
    #expect(files.allSatisfy { $0.path.hasPrefix("MoGe3ViTLF16.mlpackage/") })
    #expect(files.allSatisfy { $0.asset?.hasPrefix("MoGe3ViTLF16-") == true })
    #expect(files.allSatisfy { $0.sha256?.count == 64 })
    #expect(files.last!.size > 600_000_000)
    #expect(DPModelManifest.moge3BaseURL.absoluteString.hasSuffix("/moge-3-vitl-coreml/"))
  }

  @Test func theModelsLiveInTheHelpersFolder() {
    #expect(DPModelStore.defaultFolder.path.hasSuffix("DT Hub/Data/Helpers"))
    #expect(DPModelStore().folder == DPModelStore.defaultFolder)
  }

  @Test func theModelsOfTheOldFolderAreMovedToTheNewOne() throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appendingPathComponent("dp-adopt-\(UUID().uuidString)", isDirectory: true)
    defer { try? manager.removeItem(at: root) }
    let old = root.appendingPathComponent("DepthPose"), new = root.appendingPathComponent("Helpers")
    func make(_ folder: URL, _ name: String, _ content: String) throws {
      let model = folder.appendingPathComponent(name)
      try manager.createDirectory(at: model, withIntermediateDirectories: true)
      try Data(content.utf8).write(to: model.appendingPathComponent("f"))
    }
    func content(_ folder: URL, _ name: String) -> String? {
      try? String(contentsOf: folder.appendingPathComponent(name).appendingPathComponent("f"), encoding: .utf8)
    }

    DPModelStore.adoptModels(from: old, into: new)  // a first install: nothing to move
    #expect(manager.fileExists(atPath: new.path), "the folder is made anyway")

    let names = ["DepthAnythingV2BaseF16", "DepthAnything3MonoLargeF16", "DWPoseL384F16", "MoGe3ViTLF16"].flatMap { ["\($0).mlpackage", "\($0).mlmodelc"] }
    for name in names { try make(old, name, "old") }
    try make(new, "DWPoseL384F16.mlmodelc", "already there")  // another plug-in put it there
    try make(old, "someone-elses.txt", "kept")
    DPModelStore.adoptModels(from: old, into: new)
    for name in names where name != "DWPoseL384F16.mlmodelc" {
      #expect(content(new, name) == "old", "\(name)")
      #expect(content(old, name) == nil, "\(name)")
    }
    #expect(content(new, "DWPoseL384F16.mlmodelc") == "already there", "nothing is overwritten")
    #expect(content(old, "DWPoseL384F16.mlmodelc") == nil, "a second copy of a model that is already there goes")
    #expect(content(old, "someone-elses.txt") == "kept", "a folder with something left in it stays")
  }

  @Test func theOldFolderGoesOnceItIsEmpty() throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appendingPathComponent("dp-adopt-\(UUID().uuidString)", isDirectory: true)
    defer { try? manager.removeItem(at: root) }
    let old = root.appendingPathComponent("DepthPose")
    try manager.createDirectory(at: old.appendingPathComponent("DWPoseL384F16.mlmodelc"), withIntermediateDirectories: true)
    try Data().write(to: old.appendingPathComponent(".DS_Store"))
    for name in ["DepthAnythingV2SmallF16.mlpackage", "DepthAnythingV2SmallF16.mlmodelc", ".download-abc"] {
      try manager.createDirectory(at: old.appendingPathComponent(name), withIntermediateDirectories: true)
    }
    DPModelStore.adoptModels(from: old, into: root.appendingPathComponent("Helpers"))
    #expect(!manager.fileExists(atPath: old.path))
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

  // MARK: The model of the version before

  private func upgrading(_ folder: URL, opens: Bool = true) throws -> DPModelStore {
    let old = folder.appendingPathComponent("Old.mlmodelc")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("ok".utf8).write(to: old.appendingPathComponent("marker"))
    var made = store(folder, files: files(), downloader: downloader(), opens: opens)
    made.previousPackageName = "Old.mlpackage"
    return made
  }

  @Test func theModelOfBeforeIsUsedUntilTheNewOneIsThere() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try upgrading(folder)
    #expect(!store.isPresent() && store.previousIsPresent())
    #expect(store.usableURL.lastPathComponent == "Old.mlmodelc")
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("Old.mlpackage"), withIntermediateDirectories: true)
    try await store.install { _ in }
    #expect(store.usableURL == store.compiledURL)
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Old.mlmodelc").path))
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Old.mlpackage").path))
  }

  @Test func aFailedUpdateKeepsTheModelOfBefore() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    var store = try upgrading(folder)
    let d = downloader()
    d.failOn = "weight.bin"
    store = DPModelStore(
      folder: folder, files: files(), packageName: "M.mlpackage", downloader: d, compile: store.compile,
      validate: store.validate)
    store.previousPackageName = "Old.mlpackage"
    await #expect(throws: DPModelError.network("boom")) { try await store.install { _ in } }
    #expect(store.previousIsPresent())
  }

  @Test func atLaunchThePackageOfBeforeGoesAndTheModelStays() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try upgrading(folder)
    let package = folder.appendingPathComponent("Old.mlpackage")
    try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
    await store.prepareOnDisk()
    #expect(!FileManager.default.fileExists(atPath: package.path))
    #expect(store.previousIsPresent())
    // Once the new one is there (another run, another plug-in), the old one goes at the next launch.
    try FileManager.default.createDirectory(at: store.compiledURL, withIntermediateDirectories: true)
    try Data("ok".utf8).write(to: store.compiledURL.appendingPathComponent("marker"))
    await store.prepareOnDisk()
    #expect(!store.previousIsPresent())
  }
}
