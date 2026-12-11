import CoreML
import CryptoKit
import Foundation

/// One file of the model: where it goes inside the model folder (`path`), what it is called on the server below
/// `DPModelManifest.baseURL` (`asset`; a release has a flat list of files, so it can differ from `path`), how big it
/// is, and its SHA-256.
struct DPModelFile: Sendable, Equatable {
  let path: String
  let asset: String?
  let size: Int64
  let sha256: String?

  init(path: String, asset: String? = nil, size: Int64, sha256: String?) {
    self.path = path
    self.asset = asset
    self.size = size
    self.sha256 = sha256
  }
}

/// Depth Anything V2 Base, converted to Core ML for this plug-in (see `Scripts/convert_depth_model.py`): fp16, one
/// function for landscape pictures (1372×1036) and one for portrait ones (1036×1372), output already a 0–1 grey picture.
/// It runs on the GPU. The original weights are CC BY-NC 4.0 (Lihe Yang et al.): the converted files carry that licence.
enum DPModelManifest {
  static let baseURL = URL(
    string: "https://github.com/EXistenz-78/dt-hub/releases/download/depth-anything-v2-base-1036-coreml/")!
  static let packageName = "DepthAnythingV2Base1036F16.mlpackage"
  /// What 1.2 downloaded (1036×784): still used until the new one is downloaded, then removed.
  static let previousPackageName = "DepthAnythingV2BaseF16.mlpackage"
  static let depthAnythingBaseF16: [DPModelFile] = [
    DPModelFile(
      path: "\(packageName)/Manifest.json", asset: "DepthAnythingV2Base1036F16-Manifest.json", size: 617,
      sha256: "c9aec3911db8a6968467afd619cecd812db4ee92c777aa886d5cd96e9fb67de2"),
    DPModelFile(
      path: "\(packageName)/Data/com.apple.CoreML/model.mlmodel", asset: "DepthAnythingV2Base1036F16-model.mlmodel",
      size: 418_024, sha256: "2feb4aa7c4e6a3956ee382651c8f2e488bbf67a9d6283a9f43dfb206a2c49bfe"),
    DPModelFile(
      path: "\(packageName)/Data/com.apple.CoreML/weights/weight.bin", asset: "DepthAnythingV2Base1036F16-weight.bin",
      size: 214_544_704, sha256: "5c442eb71db66511eee820fddb6439ba45bd8c7b985708c315ffb75fdf7f74bc"),
  ]
}

/// DWPose-L (`dw-ll_ucoco_384`), converted to Core ML for this plug-in (see `Scripts/convert_pose_model.py`): float16,
/// input a 288×384 RGB crop of a person (the normalisation is inside), output the two SimCC vectors of the 133
/// keypoints of COCO-WholeBody. DWPose is Apache-2.0 (IDEA-Research, Zhendong Yang et al.; weights `yzd-v/DWPose`).
extension DPModelManifest {
  static let dwposeLBaseURL = URL(
    string: "https://github.com/EXistenz-78/dt-hub/releases/download/dwpose-l-coreml/")!
  static let dwposeLPackageName = "DWPoseL384F16.mlpackage"
  static let dwposeLF16: [DPModelFile] = [
    DPModelFile(
      path: "\(dwposeLPackageName)/Manifest.json", asset: "DWPoseL384F16-Manifest.json", size: 617,
      sha256: "65bf603ed9d11c56f9d3209178a6032bff2eeb385a4cb938135d2fefff5ba4be"),
    DPModelFile(
      path: "\(dwposeLPackageName)/Data/com.apple.CoreML/model.mlmodel", asset: "DWPoseL384F16-model.mlmodel",
      size: 139_633, sha256: "f9d97464e6b77682de65fe3bfaba34fab7562d0ac0494c2bde33c9a461c8a7a5"),
    DPModelFile(
      path: "\(dwposeLPackageName)/Data/com.apple.CoreML/weights/weight.bin", asset: "DWPoseL384F16-weight.bin",
      size: 67_199_424, sha256: "64691178575c974d0e5ccb59051a385546a54b78f3d42d63786ccca067d15810"),
  ]
}

/// MoGe-3 ViT-L, converted to Core ML for this plug-in (see `Scripts/convert_moge_model.py`): fp16, functions for
/// landscape (966×728), portrait (728×966) and square (840×840) pictures; outputs normals, point map, validity mask and
/// metric scale. MoGe is MIT (Microsoft); the DINOv2 code inside it is Apache-2.0.
extension DPModelManifest {
  static let moge3BaseURL = URL(
    string: "https://github.com/EXistenz-78/dt-hub/releases/download/moge-3-vitl-coreml/")!
  static let moge3PackageName = "MoGe3ViTLF16.mlpackage"
  static let moge3ViTLF16: [DPModelFile] = [
    DPModelFile(
      path: "\(moge3PackageName)/Manifest.json", asset: "MoGe3ViTLF16-Manifest.json", size: 617,
      sha256: "ee2e41d99300769553a80ecce2738ec81fb34e8f9aa2bf646d36d99770450a87"),
    DPModelFile(
      path: "\(moge3PackageName)/Data/com.apple.CoreML/model.mlmodel", asset: "MoGe3ViTLF16-model.mlmodel",
      size: 1_184_191, sha256: "75b8784a2e5d57c38dc558eef9aea09eef474d2b2232662a19062cfb797e5c53"),
    DPModelFile(
      path: "\(moge3PackageName)/Data/com.apple.CoreML/weights/weight.bin", asset: "MoGe3ViTLF16-weight.bin",
      size: 695_803_264, sha256: "0ee22626e3338c7f0655c806dac9a77b150b69b74b3a1897b1efd6fd7a47f8c7"),
  ]
}

/// A flag one install at a time can take.
final class DPBusyFlag: @unchecked Sendable {
  private let lock = NSLock()
  private var taken = false
  func tryAcquire() -> Bool {
    lock.withLock {
      if taken { return false }
      taken = true
      return true
    }
  }
  func release() { lock.withLock { taken = false } }
}

/// Where a model lives on disk, and how it gets there: download, check, compile, move into place. Nothing is left
/// half done.
struct DPModelStore: Sendable {
  let folder: URL
  let files: [DPModelFile]
  let packageName: String
  /// The model an earlier version used for the same job: it stands in until this one is there.
  var previousPackageName: String?
  /// The release the files are asked from (`DPModelManifest.baseURL` for the depth model).
  let baseURL: URL
  let downloader: any DPFileDownloading
  let compile: @Sendable (URL) throws -> URL
  let validate: @Sendable (URL) -> Bool
  private let busy = DPBusyFlag()

  init(
    folder: URL = DPModelStore.defaultFolder, files: [DPModelFile] = DPModelManifest.depthAnythingBaseF16,
    packageName: String = DPModelManifest.packageName, baseURL: URL = DPModelManifest.baseURL,
    downloader: any DPFileDownloading = DPDownloader(),
    compile: @escaping @Sendable (URL) throws -> URL = { try MLModel.compileModel(at: $0) },
    validate: @escaping @Sendable (URL) -> Bool = { (try? MLModel(contentsOf: $0)) != nil }
  ) {
    self.folder = folder
    self.files = files
    self.packageName = packageName
    self.previousPackageName = packageName == DPModelManifest.packageName ? DPModelManifest.previousPackageName : nil
    self.baseURL = baseURL
    self.downloader = downloader
    self.compile = compile
    self.validate = validate
  }

  /// `~/Library/Application Support/DT Hub/Data/Helpers`: the helper models. Shared by the plug-ins: one that needs a
  /// model asks for it here under the same name, so it is on the disk once, whoever downloaded it.
  static var defaultFolder: URL { dataFolder("Helpers") }

  /// Where they were up to 1.2.
  static var oldFolder: URL { dataFolder("DepthPose") }

  private static func dataFolder(_ name: String) -> URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DT Hub/Data/\(name)", isDirectory: true)
  }

  /// Makes the models' folder and moves into it what an earlier version left in its own: only this plug-in's models,
  /// never over something that is already there (then the old copy goes). Its dead files go too, and the old folder
  /// once nothing is left in it.
  static func adoptModels(from old: URL = oldFolder, into folder: URL = defaultFolder) {
    let manager = FileManager.default
    try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
    let packages = [
      DPModelManifest.packageName, DPModelManifest.previousPackageName, DPModelManifest.dwposeLPackageName,
      DPModelManifest.moge3PackageName,
    ]
    for package in packages {
      let compiled = (package as NSString).deletingPathExtension + ".mlmodelc"
      for name in [package, compiled] {
        try? manager.moveItem(at: old.appendingPathComponent(name), to: folder.appendingPathComponent(name))
      }
      if manager.fileExists(atPath: folder.appendingPathComponent(compiled).path) {
        for name in [package, compiled] { try? manager.removeItem(at: old.appendingPathComponent(name)) }
      }
    }
    // The small depth model of before the Base one, and downloads cut short.
    for name in (try? manager.contentsOfDirectory(atPath: old.path)) ?? []
    where name.hasPrefix("DepthAnythingV2SmallF16.") || name.hasPrefix(".download-") {
      try? manager.removeItem(at: old.appendingPathComponent(name))
    }
    if let left = try? manager.contentsOfDirectory(atPath: old.path), left.allSatisfy({ $0 == ".DS_Store" }) {
      try? manager.removeItem(at: old)
    }
  }

  var packageURL: URL { folder.appendingPathComponent(packageName, isDirectory: true) }
  var compiledURL: URL {
    folder.appendingPathComponent((packageName as NSString).deletingPathExtension + ".mlmodelc", isDirectory: true)
  }

  private var previousCompiledURL: URL? {
    previousPackageName.map {
      folder.appendingPathComponent(($0 as NSString).deletingPathExtension + ".mlmodelc", isDirectory: true)
    }
  }

  /// A compiled model of before is on the disk (not opened).
  var hasPreviousOnDisk: Bool { previousCompiledURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

  func previousIsPresent() -> Bool { hasPreviousOnDisk && previousCompiledURL.map(validate) == true }

  /// The model to run: this one, or the one of before while this one is not there.
  var usableURL: URL {
    if !FileManager.default.fileExists(atPath: compiledURL.path), hasPreviousOnDisk, let previousCompiledURL {
      return previousCompiledURL
    }
    return compiledURL
  }

  private func discardPreviousPackage() {
    if let previousPackageName { try? FileManager.default.removeItem(at: folder.appendingPathComponent(previousPackageName)) }
  }

  private func discardPrevious() {
    discardPreviousPackage()
    if let previousCompiledURL { try? FileManager.default.removeItem(at: previousCompiledURL) }
  }

  /// The compiled model is there and opens.
  func isPresent() -> Bool {
    FileManager.default.fileExists(atPath: compiledURL.path) && validate(compiledURL)
  }

  /// Every file of the model is in the folder, under its path (a package someone put there by hand).
  func hasPackageOnDisk() -> Bool {
    files.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.path).path) }
  }

  /// Names the temporary folders of this run of the app. The folder is shared, and every plug-in is in this process.
  private static var temporaryPrefix: String { ".download-\(ProcessInfo.processInfo.processIdentifier)-" }

  /// Removes what an install that was cut short (the app quit) left behind, not what is being downloaded now.
  func cleanUpLeftovers() {
    let manager = FileManager.default
    for name in (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
    where name.hasPrefix(".download-") && !name.hasPrefix(Self.temporaryPrefix) {
      try? manager.removeItem(at: folder.appendingPathComponent(name))
    }
  }

  /// At launch. A package someone put in the folder by hand is checked and compiled; a package beside a compiled model
  /// that opens is not needed (versions up to 1.2 kept both) and is removed.
  func prepareOnDisk() async {
    cleanUpLeftovers()
    if isPresent() {
      try? FileManager.default.removeItem(at: packageURL)
      discardPrevious()
    } else {
      if hasPreviousOnDisk { discardPreviousPackage() }
      if hasPackageOnDisk() { try? await installLocalPackage(from: folder) }
    }
  }

  /// Downloads, checks, compiles and moves the compiled model into place. `progress` goes from 0 to 1.
  func install(progress: @escaping @Sendable (Double) -> Void) async throws {
    try await perform(progress: progress) { temp in
      let total = max(1, files.reduce(0) { $0 + $1.size })
      var done: Int64 = 0
      progress(0)
      for file in files {
        try Task.checkCancellation()
        let destination = temp.appendingPathComponent(file.path)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let before = done
        let url = baseURL.appendingPathComponent(file.asset ?? file.path)
        try await downloader.download(url, to: destination) { progress(min(1, Double(before + $0) / Double(total))) }
        try Self.verify(file, at: destination)
        done += file.size
        progress(min(1, Double(done) / Double(total)))
      }
    }
  }

  /// Takes a package that is already on disk (`directory` holds the package under the paths of `files`, as after a
  /// download): checks it like a download and compiles it. The original stays where it is, unless that is the models'
  /// folder itself, where only compiled models are kept.
  func installLocalPackage(from directory: URL) async throws {
    try await perform(progress: { _ in }) { temp in
      let manager = FileManager.default
      for file in files {
        try Task.checkCancellation()
        let source = directory.appendingPathComponent(file.path)
        guard manager.fileExists(atPath: source.path) else { throw DPModelError.wrongSize(file.path) }
        let destination = temp.appendingPathComponent(file.path)
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.copyItem(at: source, to: destination)
        try Self.verify(file, at: destination)
      }
    }
  }

  /// The shared frame of both installs: a temporary folder `fill` puts the checked files in, then compile, move,
  /// validate. Whatever happens, no temporary folder stays.
  private func perform(
    progress: @escaping @Sendable (Double) -> Void, fill: (URL) async throws -> Void
  ) async throws {
    guard busy.tryAcquire() else { throw DPModelError.busy }
    defer { busy.release() }
    let manager = FileManager.default
    let temp = folder.appendingPathComponent(Self.temporaryPrefix + UUID().uuidString, isDirectory: true)
    var compiled: URL?
    defer {
      try? manager.removeItem(at: temp)
      if let compiled { try? manager.removeItem(at: compiled) }
    }
    do {
      try manager.createDirectory(at: temp, withIntermediateDirectories: true)
      try await fill(temp)
      try Task.checkCancellation()
      do {
        compiled = try compile(temp.appendingPathComponent(packageName))
      } catch {
        throw DPModelError.compileFailed
      }
      try? manager.removeItem(at: compiledURL)
      try manager.moveItem(at: compiled!, to: compiledURL)
      compiled = nil
      guard validate(compiledURL) else {
        try? manager.removeItem(at: compiledURL)
        throw DPModelError.compileFailed
      }
      try? manager.removeItem(at: packageURL)
      discardPrevious()
      progress(1)
    } catch let error as DPModelError {
      throw error
    } catch is CancellationError {
      throw DPModelError.cancelled
    } catch {
      throw DPModelError.network(error.localizedDescription)
    }
  }

  private static func verify(_ file: DPModelFile, at url: URL) throws {
    let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? -1
    guard size == file.size else { throw DPModelError.wrongSize(file.path) }
    if let expected = file.sha256, try sha256(of: url) != expected { throw DPModelError.wrongChecksum(file.path) }
  }

  /// SHA-256 of a file, read a megabyte at a time.
  static func sha256(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }
}
