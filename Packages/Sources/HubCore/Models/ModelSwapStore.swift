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

/// The other text encoders and VAEs the user gave, and the ones chosen (`model-files.json`). A list belongs to the
/// original file: every model with that text encoder, or that VAE, offers it. A model whose specification names no file
/// has a list of its own. The choice is by model file and holds for every project. Nothing checks that a file fits: the
/// user chooses.
@MainActor @Observable
public final class ModelSwapStore {
  private struct Part: Codable, Equatable {
    var selected: String?
    /// The model's own list: when it names no original, and what an earlier version saved until `share` moves it.
    var added: [String] = []
    /// The original the choice was made against: removing an alternative finds who chose it.
    var original: String?

    var isEmpty: Bool { selected == nil && added.isEmpty }
  }

  /// By model file, then by part.
  private var models: [String: [ModelPart: Part]]
  /// By part, then by original file.
  private var shared: [ModelPart: [String: [String]]]
  @ObservationIgnored private let fileURL: URL

  public static var defaultFileURL: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DT Hub", isDirectory: true)
      .appendingPathComponent("model-files.json")
  }

  public init(fileURL: URL = ModelSwapStore.defaultFileURL) {
    self.fileURL = fileURL
    (models, shared) = Self.read(fileURL)
  }

  /// The alternatives a model offers for a part whose original is `original`.
  public func added(_ model: String, _ part: ModelPart, original: String?) -> [String] {
    var list = original.flatMap { shared[part]?[$0] } ?? []
    for file in models[model]?[part]?.added ?? [] where file != original && !list.contains(file) { list.append(file) }
    return list
  }

  public func selected(_ model: String, _ part: ModelPart) -> String? { models[model]?[part]?.selected }

  /// The parts of a model with something to choose besides the original.
  public func partsWithAlternatives(of model: CatalogModel) -> [ModelPart] {
    ModelPart.allCases.filter { part in
      let original = part == .textEncoder ? model.details.textEncoder : model.details.autoencoder
      return !added(model.file, part, original: original).isEmpty
    }
  }

  /// Adds a file to the alternatives and chooses it for this model. The original file is not added: giving it goes back
  /// to it.
  public func add(_ file: String, to model: String, _ part: ModelPart, original: String?) {
    guard !file.isEmpty else { return }
    guard file != original else { return revert(model, part) }
    if let original, shared[part]?[original]?.contains(file) != true {
      shared[part, default: [:]][original, default: []].append(file)
      write()
    }
    change(model, part) { entry in
      if original == nil, !entry.added.contains(file) { entry.added.append(file) }
      entry.selected = file
      entry.original = original
    }
  }

  /// Chooses a file of the alternatives; nil is the original.
  public func select(_ file: String?, for model: String, _ part: ModelPart, original: String?) {
    if let file, !added(model, part, original: original).contains(file) { return }
    change(model, part) { entry in
      entry.selected = file
      entry.original = original
    }
  }

  /// Takes a file off the alternatives, for every model with this original (the file itself stays on the disk): those
  /// that had chosen it go back to the original.
  public func remove(_ file: String, from model: String, _ part: ModelPart, original: String?) {
    if let original, let list = shared[part]?[original] {
      let left = list.filter { $0 != file }
      shared[part]?[original] = left.isEmpty ? nil : left
      write()
    }
    let sharing = models.filter { $0.key == model || (original != nil && $0.value[part]?.original == original) }.keys
    for other in sharing {
      change(other, part) { entry in
        entry.added.removeAll { $0 == file }
        if entry.selected == file { entry.selected = nil }
      }
    }
  }

  /// Back to the original; the alternatives stay.
  public func revert(_ model: String, _ part: ModelPart) {
    change(model, part) { $0.selected = nil }
  }

  /// Moves the lists an earlier version kept by model under their original file, now that the catalog says which it is.
  public func share(_ catalog: [CatalogModel]) {
    var changed = false
    for model in catalog {
      for part in ModelPart.allCases {
        let named = part == .textEncoder ? model.details.textEncoder : model.details.autoencoder
        guard let original = named, var entry = models[model.file]?[part],
          !entry.added.isEmpty || entry.original != original
        else { continue }
        for file in entry.added where file != original && shared[part]?[original]?.contains(file) != true {
          shared[part, default: [:]][original, default: []].append(file)
        }
        entry.added = []
        entry.original = original
        if entry.selected == original { entry.selected = nil }
        // A model described with another original keeps what it had chosen.
        if let chosen = entry.selected, shared[part]?[original]?.contains(chosen) != true {
          shared[part, default: [:]][original, default: []].append(chosen)
        }
        models[model.file]?[part] = entry.isEmpty ? nil : entry
        if models[model.file]?.isEmpty == true { models[model.file] = nil }
        changed = true
      }
    }
    if changed { write() }
  }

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
    models[model, default: [:]][part] = entry.isEmpty ? nil : entry
    if models[model]?.isEmpty == true { models[model] = nil }
    write()
  }

  /// The key of the shared lists, next to the model files.
  private static let sharedKey = "shared"

  /// Read piece by piece: one that cannot be read does not take the others away.
  private static func read(_ url: URL) -> ([String: [ModelPart: Part]], [ModelPart: [String: [String]]]) {
    guard let data = try? Data(contentsOf: url),
      var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return ([:], [:]) }
    func strings(_ value: Any?) -> [String] { (value as? [Any] ?? []).compactMap { $0 as? String } }
    var shared: [ModelPart: [String: [String]]] = [:]
    let lists = object.removeValue(forKey: sharedKey) as? [String: Any] ?? [:]
    for part in ModelPart.allCases {
      for (original, value) in lists[part.rawValue] as? [String: Any] ?? [:] {
        let files = strings(value)
        if !files.isEmpty { shared[part, default: [:]][original] = files }
      }
    }
    var models: [String: [ModelPart: Part]] = [:]
    for (model, value) in object {
      guard let parts = value as? [String: Any] else { continue }
      for part in ModelPart.allCases {
        guard let entry = parts[part.rawValue] as? [String: Any] else { continue }
        let added = strings(entry["added"])
        let original = entry["original"] as? String
        let offered = added + (original.flatMap { shared[part]?[$0] } ?? [])
        let selected = (entry["selected"] as? String).flatMap { offered.contains($0) ? $0 : nil }
        let read = Part(selected: selected, added: added, original: original)
        if !read.isEmpty { models[model, default: [:]][part] = read }
      }
    }
    return (models, shared)
  }

  /// A failed write only loses the change at the next launch.
  private func write() {
    func keyed<T>(_ parts: [ModelPart: T]) -> [String: T] {
      Dictionary(uniqueKeysWithValues: parts.map { ($0.key.rawValue, $0.value) })
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    guard let entries = try? encoder.encode(models.mapValues(keyed)),
      var object = (try? JSONSerialization.jsonObject(with: entries)) as? [String: Any]
    else { return }
    let lists = shared.filter { !$0.value.isEmpty }
    if !lists.isEmpty { object[Self.sharedKey] = keyed(lists) }
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else {
      return
    }
    try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? data.write(to: fileURL, options: .atomic)
  }
}
