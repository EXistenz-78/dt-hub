import Foundation
import HubKit

/// Deletes an installed model: its card in the models folder's `DTH_models.json`, and its files to the Trash. A file
/// (text encoder, VAE, even the model file) that anything else uses stays where it is. Encoders and VAE go only when
/// the model's card names them. `custom.json` is only read, for the files of models DT Hub has not imported.
public enum ModelRemoval {
  public struct Plan: Equatable, Sendable {
    public let model: String
    /// The model's files that nothing else uses, the model file first when it is one of them.
    public let trash: [String]
    /// The model's files that stay because something else uses them.
    public let kept: [String]
  }

  public enum Failure: Error, Equatable {
    /// `DTH_models.json` or `custom.json` is there but cannot be read as a list: nothing is touched, as what is shared
    /// is unknown.
    case unreadableList
  }

  /// `others` are the files the rest of the app knows to be in use: those of the other installed models (the official
  /// ones are not in `custom.json`) and the ones the user gave them in this tab.
  public static func plan(
    for model: CatalogModel, others: Set<String>, in folder: URL, fileManager: FileManager = .default
  ) throws -> Plan {
    let cards = try read(DTHCardsFile(folder: folder, kind: .models).url) ?? [:]
    var used = others
    // Only the model file and what its own card names: never a file the user gave it in the tab.
    var own: [String] = [model.file]
    for (file, card) in cards.sorted(by: { $0.key < $1.key }) {
      if file == model.file {
        own += files(in: card)
      } else {
        used.formUnion(files(in: card))
      }
    }
    // A model that was just converted may only be in custom.json. The entries of models no longer there (this app does
    // not take them out) keep nothing.
    let custom = try read(folder.appendingPathComponent(DTHCardKind.models.originalName)) ?? [:]
    for (file, card) in custom
    where file != model.file && fileManager.fileExists(atPath: folder.appendingPathComponent(file).path) {
      used.formUnion(files(in: card))
    }
    var seen: Set<String> = []
    let present = own.filter {
      isPlainName($0) && seen.insert($0).inserted
        && fileManager.fileExists(atPath: folder.appendingPathComponent($0).path)
    }
    return Plan(
      model: model.file, trash: present.filter { !used.contains($0) }, kept: present.filter { used.contains($0) })
  }

  /// Moves the plan's files (each with its `-tensordata`) to the Trash and takes the model out of `DTH_models.json`.
  /// The model file goes first: when that fails nothing else is changed. Nothing is ever deleted for good.
  public static func perform(
    _ plan: Plan, in folder: URL, fileManager: FileManager = .default,
    trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
  ) throws {
    try DTHCardsFile.exclusively { try remove(plan, in: folder, fileManager: fileManager, trash: trash) }
  }

  private static func remove(
    _ plan: Plan, in folder: URL, fileManager: FileManager, trash: (URL) throws -> Void
  ) throws {
    let list = DTHCardsFile(folder: folder, kind: .models)
    var cards = try read(list.url)
    func discard(_ file: String) throws {
      for name in [file, file + "-tensordata"] {
        let url = folder.appendingPathComponent(name)
        if fileManager.fileExists(atPath: url.path) { try trash(url) }
      }
    }
    if plan.trash.contains(plan.model) { try discard(plan.model) }
    if cards?.removeValue(forKey: plan.model) != nil, let cards { try list.write(cards) }
    for file in plan.trash where file != plan.model { try discard(file) }
  }

  /// A name of a file inside the folder: nothing else may reach the Trash.
  static func isPlainName(_ name: String) -> Bool {
    !name.isEmpty && name != "." && name != ".." && !name.contains("/")
  }

  /// Nil when there is no file.
  static func read(_ url: URL) throws -> [String: Data]? {
    do { return try DTHCardsFile.read(url) } catch { throw Failure.unreadableList }
  }

  static func files(in card: Data) -> [String] {
    (try? JSONSerialization.jsonObject(with: card)).map(files(inValue:)) ?? []
  }

  /// Every `.ckpt` named anywhere in a specification (encoders, VAE, stages…), whatever the key.
  private static func files(inValue value: Any) -> [String] {
    switch value {
    case let text as String: text.hasSuffix(".ckpt") ? [text] : []
    case let list as [Any]: list.flatMap(files(inValue:))
    case let object as [String: Any]: object.keys.sorted().flatMap { files(inValue: object[$0]!) }
    default: []
    }
  }
}
