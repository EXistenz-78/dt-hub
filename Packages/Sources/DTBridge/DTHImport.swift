import Foundation
import HubKit

/// Where the first launch takes the cards from.
public struct DTHSources: Sendable {
  /// The models folder of the server DT Hub starts: its `DTH_` files live here, next to the originals.
  public let folder: URL
  /// The models folder of the Draw Things app.
  public let appFolder: URL
  /// DT Hub's Application Support, with the caches of what earlier versions read from the app's folder.
  public let supportFolder: URL

  public init(folder: URL, appFolder: URL, supportFolder: URL) {
    self.folder = folder
    self.appFolder = appFolder
    self.supportFolder = supportFolder
  }
}

public struct DTHImportReport: Sendable, Equatable {
  /// Originals or `DTH_` files that are there but cannot be read.
  public var unreadable: [URL] = []
  /// Cards that could not be written (the folder is not writable): used from memory for this run.
  public var unsaved: [DTHCardKind: [String: Data]] = [:]

  public init() {}
}

/// Makes the `DTH_` files the first time a models folder is used. Once that import is over, the originals are not opened.
public enum DTHImport {
  /// Left in the folder while the first import is not over.
  static let pendingMarker = ".DTH_import_pending"

  /// What is left of the first import, kind by kind.
  private struct Pending: Codable, Equatable {
    /// Files just created, still waiting for the cards of the server and of the public lists.
    var completion: Set<String> = []
    /// Files created while an original could not be read.
    var originals: Set<String> = []
  }

  /// Creates the `DTH_` files that are missing from the Draw Things files and the old caches; an existing one, whatever
  /// it holds, is left alone, unless one of its originals could not be read when it was made. Does nothing when the
  /// folder cannot be listed (a disk that is not there).
  public static func createIfMissing(_ sources: DTHSources) -> DTHImportReport {
    var report = DTHImportReport()
    let manager = FileManager.default
    guard let names = try? manager.contentsOfDirectory(atPath: sources.folder.path) else { return report }
    let onDisk = Set(names)
    var pending = self.pending(sources.folder)
    for kind in DTHCardKind.allCases {
      let file = DTHCardsFile(folder: sources.folder, kind: kind)
      if manager.fileExists(atPath: file.url.path) {
        guard let existing = try? file.read() else {
          report.unreadable.append(file.url)
          continue
        }
        guard pending.originals.contains(kind.fileName) else { continue }
        let found = imported(kind, from: sources, onDisk: onDisk)
        report.unreadable += found.unreadable
        // The folder's own original wins over every other source: without it, wait.
        if found.unreadable.contains(sources.folder.appendingPathComponent(kind.originalName)) { continue }
        let merged = existing.merging(found.cards) { _, original in original }
        guard (try? file.write(merged)) != nil else { continue }
        if found.unreadable.isEmpty { pending.originals.remove(kind.fileName) }
        continue
      }
      let found = imported(kind, from: sources, onDisk: onDisk)
      report.unreadable += found.unreadable
      do {
        try file.write(found.cards)
        pending.completion.insert(kind.fileName)
        if !found.unreadable.isEmpty { pending.originals.insert(kind.fileName) }
      } catch {
        report.unsaved[kind] = found.cards
      }
    }
    try? save(pending, in: sources.folder)
    return report
  }

  /// The cards the originals and the old cache have for the files on disk.
  private static func imported(
    _ kind: DTHCardKind, from sources: DTHSources, onDisk: Set<String>
  ) -> (cards: [String: Data], unreadable: [URL]) {
    var cards: [String: Data] = [:]
    var unreadable: [URL] = []
    for folder in [sources.folder, sources.appFolder] {
      let original = folder.appendingPathComponent(kind.originalName)
      do {
        for (name, card) in try DTHCardsFile.read(original) ?? [:] where cards[name] == nil { cards[name] = card }
      } catch {
        unreadable.append(original)
      }
    }
    for (name, card) in legacyCache(kind, in: sources.supportFolder) where cards[name] == nil { cards[name] = card }
    cards = cards.filter { onDisk.contains($0.key) }
    for (name, card) in cards { cards[name] = completed(card, kind) }
    return (cards, unreadable)
  }

  private static func pending(_ folder: URL) -> Pending {
    let data = try? Data(contentsOf: folder.appendingPathComponent(pendingMarker))
    return data.flatMap { try? JSONDecoder().decode(Pending.self, from: $0) } ?? Pending()
  }

  private static func save(_ pending: Pending, in folder: URL) throws {
    let marker = folder.appendingPathComponent(pendingMarker)
    if pending != Pending() {
      try JSONEncoder().encode(pending).write(to: marker, options: .atomic)
    } else if FileManager.default.fileExists(atPath: marker.path) {
      try FileManager.default.removeItem(at: marker)
    }
  }

  /// Whether some file still waits for `complete`.
  static func isPending(_ folder: URL) -> Bool { !pending(folder).completion.isEmpty }

  /// The second half of the first launch, once the server has answered: in the files just created, the models and LoRAs
  /// still without a card take the server's, then (models only) the public lists'. It is tried again while there are no
  /// lists.
  static func complete(
    folder: URL, files: [String], server: [DTHCardKind: [String: Data]], lists: [String: Data]
  ) throws {
    var pending = self.pending(folder)
    for kind in DTHCardKind.allCases where pending.completion.contains(kind.fileName) {
      let file = DTHCardsFile(folder: folder, kind: kind)
      guard var cards = try file.read() else { continue }
      var added = false
      for name in files where cards[name] == nil {
        let listed = kind == .models && !name.contains("_lora_") ? lists[name] : nil
        if let card = server[kind]?[name] {
          cards[name] = serverCopy(card, kind)
        } else if let listed {
          cards[name] = completed(listed, kind)
        } else {
          continue
        }
        added = true
      }
      if added { try file.write(cards) }
    }
    guard !lists.isEmpty else { return }
    pending.completion = []
    try save(pending, in: folder)
  }

  /// Marks a card as copied from the server: the server DT Hub starts keeps using its built-in one instead of the copy.
  private static let sourceKey = "dth_source"

  private static func serverCopy(_ card: Data, _ kind: DTHCardKind) -> Data {
    let card = completed(card, kind)
    guard var json = (try? JSONSerialization.jsonObject(with: card)) as? [String: Any] else { return card }
    json[sourceKey] = "server"
    return (try? JSONSerialization.data(withJSONObject: json)) ?? card
  }

  /// Brings the copies of the server's cards up to date with what it says now: a newer server may describe a built-in
  /// model differently, and removing a model reads its files from these cards.
  static func refresh(folder: URL, server: [DTHCardKind: [String: Data]]) throws {
    for kind in DTHCardKind.allCases {
      let file = DTHCardsFile(folder: folder, kind: kind)
      guard var cards = try file.read() else { continue }
      var changed = false
      for (name, card) in cards {
        guard let current = (try? JSONSerialization.jsonObject(with: card)) as? [String: Any],
          current[sourceKey] as? String == "server", let said = server[kind]?[name]
        else { continue }
        let copy = serverCopy(said, kind)
        guard let new = (try? JSONSerialization.jsonObject(with: copy)) as? [String: Any],
          !(new as NSDictionary).isEqual(to: current)
        else { continue }
        cards[name] = copy
        changed = true
      }
      if changed { try file.write(cards) }
    }
  }

  /// The card with the fields the server's decoder requires: without one of them it drops the card without a word.
  private static func completed(_ card: Data, _ kind: DTHCardKind) -> Data {
    guard var json = (try? JSONSerialization.jsonObject(with: card)) as? [String: Any] else { return card }
    var defaults: [String: Any] = ["name": json["file"] ?? "", "prefix": ""]
    if kind == .models { defaults.merge(["upcast_attention": false, "default_scale": 8]) { first, _ in first } }
    for (key, value) in defaults where json[key] == nil { json[key] = value }
    return (try? JSONSerialization.data(withJSONObject: json)) ?? card
  }

  /// `custom-models.json` / `custom-loras.json`: what DT Hub up to 2.2 kept of the Draw Things app's files.
  private static func legacyCache(_ kind: DTHCardKind, in support: URL) -> [String: Data] {
    let url = support.appendingPathComponent(kind == .models ? "custom-models.json" : "custom-loras.json")
    guard let data = try? Data(contentsOf: url),
      let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let models = object["models"] as? [String: String]
    else { return [:] }
    return models.mapValues { Data($0.utf8) }
  }
}
