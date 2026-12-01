import Foundation
import HubKit
import Observation

/// The files of a model the user can replace.
public enum ModelPart: String, Codable, CaseIterable, Sendable {
  case textEncoder, vae
}

extension ModelSwap {
  /// A choice kept from before (a queue entry) as it can run now: only the files the server still has.
  public func limited(to files: Set<String>) -> (swap: ModelSwap?, missing: [ModelPart: String]) {
    var swap = ModelSwap()
    var missing: [ModelPart: String] = [:]
    if let file = textEncoder {
      if files.contains(file) { swap.textEncoder = file } else { missing[.textEncoder] = file }
    }
    if let file = autoencoder {
      if files.contains(file) { swap.autoencoder = file } else { missing[.vae] = file }
    }
    return (swap.isEmpty ? nil : swap, missing)
  }
}

/// The other text encoders and VAEs the user gave each model, and the ones chosen (`model-files.json`). The choice is
/// by model file and holds for every project. Nothing checks that a file fits the model: the user chooses.
@MainActor @Observable
public final class ModelSwapStore {
  private struct Part: Codable, Equatable {
    var selected: String?
    var added: [String] = []
  }

  /// By model file, then by part.
  private var models: [String: [ModelPart: Part]]
  @ObservationIgnored private let fileURL: URL

  public static var defaultFileURL: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DT Hub", isDirectory: true)
      .appendingPathComponent("model-files.json")
  }

  public init(fileURL: URL = ModelSwapStore.defaultFileURL) {
    self.fileURL = fileURL
    models = Self.read(fileURL)
  }

  public func added(_ model: String, _ part: ModelPart) -> [String] { models[model]?[part]?.added ?? [] }

  public func selected(_ model: String, _ part: ModelPart) -> String? { models[model]?[part]?.selected }

  /// Adds a file to a model's list and chooses it. The original file is not added: giving it goes back to it.
  public func add(_ file: String, to model: String, _ part: ModelPart, original: String?) {
    guard !file.isEmpty else { return }
    change(model, part) { entry in
      if file == original {
        entry.selected = nil
      } else {
        if !entry.added.contains(file) { entry.added.append(file) }
        entry.selected = file
      }
    }
  }

  /// Chooses a file of the list; nil is the original.
  public func select(_ file: String?, for model: String, _ part: ModelPart) {
    change(model, part) { entry in
      if let file, !entry.added.contains(file) { return }
      entry.selected = file
    }
  }

  /// Takes a file off the list (the file itself stays on the disk).
  public func remove(_ file: String, from model: String, _ part: ModelPart) {
    change(model, part) { entry in
      entry.added.removeAll { $0 == file }
      if entry.selected == file { entry.selected = nil }
    }
  }

  /// Back to the original; the list stays.
  public func revert(_ model: String, _ part: ModelPart) { select(nil, for: model, part) }

  /// What a job of `model` uses: the chosen files that the server has. A chosen file it does not have is in `missing`:
  /// the original is used, and the choice stays.
  public func resolve(model: CatalogModel, files: Set<String>) -> (swap: ModelSwap?, missing: [ModelPart: String]) {
    var swap = ModelSwap()
    var missing: [ModelPart: String] = [:]
    for part in ModelPart.allCases {
      let original = part == .textEncoder ? model.details.textEncoder : model.details.autoencoder
      guard let file = selected(model.file, part), file != original else { continue }
      guard files.contains(file) else {
        missing[part] = file
        continue
      }
      if part == .textEncoder { swap.textEncoder = file } else { swap.autoencoder = file }
    }
    return (swap.isEmpty ? nil : swap, missing)
  }

  private func change(_ model: String, _ part: ModelPart, _ body: (inout Part) -> Void) {
    var entry = models[model]?[part] ?? Part()
    let before = entry
    body(&entry)
    guard entry != before else { return }
    models[model, default: [:]][part] = entry == Part() ? nil : entry
    if models[model]?.isEmpty == true { models[model] = nil }
    write()
  }

  /// Read piece by piece: one that cannot be read does not take the others away.
  private static func read(_ url: URL) -> [String: [ModelPart: Part]] {
    guard let data = try? Data(contentsOf: url),
      let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return [:] }
    var result: [String: [ModelPart: Part]] = [:]
    for (model, value) in object {
      guard let parts = value as? [String: Any] else { continue }
      for part in ModelPart.allCases {
        guard let entry = parts[part.rawValue] as? [String: Any] else { continue }
        let added = (entry["added"] as? [Any] ?? []).compactMap { $0 as? String }
        let selected = (entry["selected"] as? String).flatMap { added.contains($0) ? $0 : nil }
        if !added.isEmpty { result[model, default: [:]][part] = Part(selected: selected, added: added) }
      }
    }
    return result
  }

  /// A failed write only loses the change at the next launch.
  private func write() {
    let object = models.mapValues { parts in
      Dictionary(uniqueKeysWithValues: parts.map { ($0.key.rawValue, $0.value) })
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let data = try? encoder.encode(object) else { return }
    try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: fileURL, options: .atomic)
  }
}
