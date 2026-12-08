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

/// Makes the `DTH_` files the first time a models folder is used. Later launches never open the originals.
public enum DTHImport {
  /// Left in the folder until the cards of the server and of the public lists have been added.
  static let pendingMarker = ".DTH_import_pending"

  /// Creates the `DTH_` files that are missing from the Draw Things files and the old caches; an existing one, whatever
  /// it holds, is left alone. Does nothing when the folder cannot be listed (a disk that is not there).
  public static func createIfMissing(_ sources: DTHSources) -> DTHImportReport {
    var report = DTHImportReport()
    let manager = FileManager.default
    guard let names = try? manager.contentsOfDirectory(atPath: sources.folder.path) else { return report }
    let onDisk = Set(names)
    var created = false
    for kind in DTHCardKind.allCases {
      let file = DTHCardsFile(folder: sources.folder, kind: kind)
      if manager.fileExists(atPath: file.url.path) {
        if (try? file.read()) == nil { report.unreadable.append(file.url) }
        continue
      }
      var cards: [String: Data] = [:]
      for folder in [sources.folder, sources.appFolder] {
        let original = folder.appendingPathComponent(kind.originalName)
        do {
          for (name, card) in try DTHCardsFile.read(original) ?? [:] where cards[name] == nil { cards[name] = card }
        } catch {
          report.unreadable.append(original)
        }
      }
      for (name, card) in legacyCache(kind, in: sources.supportFolder) where cards[name] == nil { cards[name] = card }
      cards = cards.filter { onDisk.contains($0.key) }
      for (name, card) in cards { cards[name] = completed(card, kind) }
      do {
        try file.write(cards)
        created = true
      } catch {
        report.unsaved[kind] = cards
      }
    }
    if created { manager.createFile(atPath: sources.folder.appendingPathComponent(pendingMarker).path, contents: nil) }
    return report
  }

  static func isPending(_ folder: URL) -> Bool {
    FileManager.default.fileExists(atPath: folder.appendingPathComponent(pendingMarker).path)
  }

  /// The second half of the first launch, once the server has answered: the files still without a card take the
  /// server's, then (models only) the public lists'. The marker stays while there are no lists, to try again.
  static func complete(
    folder: URL, files: [String], server: [DTHCardKind: [String: Data]], lists: [String: Data]
  ) throws {
    let marker = folder.appendingPathComponent(pendingMarker)
    guard isPending(folder) else { return }
    for kind in DTHCardKind.allCases {
      let file = DTHCardsFile(folder: folder, kind: kind)
      guard var cards = try file.read() else { continue }
      var added = false
      for name in files where cards[name] == nil {
        let listed = kind == .models && !name.contains("_lora_") ? lists[name] : nil
        if let card = server[kind]?[name] ?? listed {
          cards[name] = completed(card, kind)
          added = true
        }
      }
      if added { try file.write(cards) }
    }
    if !lists.isEmpty { try FileManager.default.removeItem(at: marker) }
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
