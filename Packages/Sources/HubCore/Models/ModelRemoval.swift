import Foundation
import HubKit

/// Deletes an installed model: its entry in the models folder's `custom.json`, and its files to the Trash. A file
/// (text encoder, VAE, even the model file) that anything else uses stays where it is. Encoders and VAE go only when
/// the model's entry names them.
public enum ModelRemoval {
  public struct Plan: Equatable, Sendable {
    public let model: String
    /// The model's files that nothing else uses, the model file first when it is one of them.
    public let trash: [String]
    /// The model's files that stay because something else uses them.
    public let kept: [String]
  }

  public enum Failure: Error, Equatable {
    /// `custom.json` is there but cannot be read as a list: nothing is touched, as what is shared is unknown.
    case unreadableList
  }

  /// `others` are the files the rest of the app knows to be in use: those of the other installed models (the official
  /// ones are not in `custom.json`) and the ones the user gave them in this tab.
  public static func plan(
    for model: CatalogModel, others: Set<String>, in folder: URL, fileManager: FileManager = .default
  ) throws -> Plan {
    let entries = try read(folder, fileManager: fileManager) ?? []
    var used = others
    // Only the model file and what its own entry names: never a file the user gave it in the tab.
    var own: [String] = [model.file]
    for entry in entries {
      if entry["file"] as? String == model.file {
        own += files(in: entry)
      } else {
        used.formUnion(files(in: entry))
      }
    }
    var seen: Set<String> = []
    let present = own.filter {
      !$0.isEmpty && !$0.contains("/") && seen.insert($0).inserted
        && fileManager.fileExists(atPath: folder.appendingPathComponent($0).path)
    }
    return Plan(
      model: model.file, trash: present.filter { !used.contains($0) }, kept: present.filter { used.contains($0) })
  }

  /// Moves the plan's files (each with its `-tensordata`) to the Trash and takes the model out of `custom.json`. The
  /// model file goes first: when that fails nothing else is changed. Nothing is ever deleted for good.
  public static func perform(
    _ plan: Plan, in folder: URL, fileManager: FileManager = .default,
    trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
  ) throws {
    let entries = try read(folder, fileManager: fileManager)
    func discard(_ file: String) throws {
      for name in [file, file + "-tensordata"] {
        let url = folder.appendingPathComponent(name)
        if fileManager.fileExists(atPath: url.path) { try trash(url) }
      }
    }
    if plan.trash.contains(plan.model) { try discard(plan.model) }
    if let entries {
      let left = entries.filter { $0["file"] as? String != plan.model }
      if left.count != entries.count {
        let list = folder.appendingPathComponent("custom.json")
        let backup = folder.appendingPathComponent("custom.json.bak-dthub")
        try? fileManager.removeItem(at: backup)
        try fileManager.copyItem(at: list, to: backup)
        try JSONSerialization.data(withJSONObject: left, options: [.prettyPrinted, .withoutEscapingSlashes])
          .write(to: list, options: .atomic)
      }
    }
    for file in plan.trash where file != plan.model { try discard(file) }
  }

  /// Nil when there is no `custom.json`.
  private static func read(_ folder: URL, fileManager: FileManager) throws -> [[String: Any]]? {
    let url = folder.appendingPathComponent("custom.json")
    guard fileManager.fileExists(atPath: url.path) else { return nil }
    guard let data = try? Data(contentsOf: url),
      let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
    else { throw Failure.unreadableList }
    return list
  }

  /// Every `.ckpt` named anywhere in a specification (encoders, VAE, stages…), whatever the key.
  private static func files(in value: Any) -> [String] {
    switch value {
    case let text as String: text.hasSuffix(".ckpt") ? [text] : []
    case let list as [Any]: list.flatMap(files(in:))
    case let object as [String: Any]: object.keys.sorted().flatMap { files(in: object[$0]!) }
    default: []
    }
  }
}
