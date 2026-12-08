import Foundation
import HubKit

/// Deletes a LoRA: its card in `DTH_loras.json` and its file to the Trash. A file a model's specification names stays.
/// `custom_lora.json` is not touched.
public enum LoRARemoval {
  public struct Plan: Equatable, Sendable {
    public let file: String
    /// False when the file is not there or something uses it: only the card goes.
    public let trashesFile: Bool
    public let isUsedByModel: Bool

    public init(file: String, trashesFile: Bool, isUsedByModel: Bool) {
      self.file = file
      self.trashesFile = trashesFile
      self.isUsedByModel = isUsedByModel
    }
  }

  /// - Throws: `ModelRemoval.Failure.unreadableList` when a list is there but cannot be read: what is shared is unknown.
  public static func plan(for file: String, in folder: URL, fileManager: FileManager = .default) throws -> Plan {
    _ = try ModelRemoval.read(DTHCardsFile(folder: folder, kind: .loras).url)
    var used: Set<String> = []
    for card in try ModelRemoval.read(DTHCardsFile(folder: folder, kind: .models).url)?.values ?? [:].values {
      used.formUnion(ModelRemoval.files(in: card))
    }
    let custom = try ModelRemoval.read(folder.appendingPathComponent(DTHCardKind.models.originalName)) ?? [:]
    for (model, card) in custom where fileManager.fileExists(atPath: folder.appendingPathComponent(model).path) {
      used.formUnion(ModelRemoval.files(in: card))
    }
    let present = ModelRemoval.isPlainName(file) && fileManager.fileExists(atPath: folder.appendingPathComponent(file).path)
    let shared = present && used.contains(file)
    return Plan(file: file, trashesFile: present && !shared, isUsedByModel: shared)
  }

  /// The file (with its `-tensordata`) goes first: when that fails the card stays.
  public static func perform(
    _ plan: Plan, in folder: URL, fileManager: FileManager = .default,
    trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
  ) throws {
    try DTHCardsFile.exclusively {
      let list = DTHCardsFile(folder: folder, kind: .loras)
      var cards = try ModelRemoval.read(list.url)
      if plan.trashesFile {
        for name in [plan.file, plan.file + "-tensordata"] {
          let url = folder.appendingPathComponent(name)
          if fileManager.fileExists(atPath: url.path) { try trash(url) }
        }
      }
      if cards?.removeValue(forKey: plan.file) != nil, let cards { try list.write(cards) }
    }
  }
}
