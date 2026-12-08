import Foundation
import HubKit

/// The Update of the Models tab: gives a card to the files of the models folder that have none. It only adds: a card
/// that is there is never changed or taken out.
public enum DTHUpdate {
  public struct Outcome: Sendable, Equatable {
    public var added: Int
    /// Originals that are there but cannot be read.
    public var unreadable: [URL]

    public init(added: Int, unreadable: [URL]) {
      self.added = added
      self.unreadable = unreadable
    }
  }

  /// The first source that describes a file wins: the folder's original, the Draw Things app's, the server's built-in
  /// card, the public lists. LoRAs come from the originals only.
  /// - Throws: when the folder cannot be listed or its `DTH_` file cannot be read: nothing is written.
  static func run(
    _ kind: DTHCardKind, sources: DTHSources, server: [String: Data], lists: [String: Data]
  ) throws -> Outcome {
    try DTHCardsFile.exclusively {
      let present = try FileManager.default.contentsOfDirectory(atPath: sources.folder.path)
        .filter { $0.hasSuffix(".ckpt") }
      let file = DTHCardsFile(folder: sources.folder, kind: kind)
      var cards = try file.read() ?? [:]
      var originals: [[String: Data]] = []
      var unreadable: [URL] = []
      for folder in [sources.folder, sources.appFolder] {
        let url = folder.appendingPathComponent(kind.originalName)
        do { originals.append(try DTHCardsFile.read(url) ?? [:]) } catch { unreadable.append(url) }
      }
      var added = 0
      for name in present where cards[name] == nil {
        if let card = originals.lazy.compactMap({ $0[name] }).first {
          cards[name] = DTHImport.completed(card, kind)
        } else if kind == .models, !name.contains("_lora_"), let card = server[name] {
          cards[name] = DTHImport.serverCopy(card, kind)
        } else if kind == .models, !name.contains("_lora_"), let card = lists[name] {
          cards[name] = DTHImport.completed(card, kind)
        } else {
          continue
        }
        added += 1
      }
      if added > 0 { try file.write(cards) }
      return Outcome(added: added, unreadable: unreadable)
    }
  }
}
