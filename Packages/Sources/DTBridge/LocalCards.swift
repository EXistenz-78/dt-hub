import DrawThingsClient
import Foundation
import HubKit

/// The specifications of the models and LoRAs of the server DT Hub starts, from the `DTH_` files of its folder. A server
/// someone else runs (and DT+) has none.
public struct LocalCards: Sendable {
  public let folder: URL
  private let unsaved: [DTHCardKind: [String: Data]]

  /// - Parameter unsaved: the cards the first launch could not write, used while the file is not there.
  public init(folder: URL, unsaved: [DTHCardKind: [String: Data]] = [:]) {
    self.folder = folder
    self.unsaved = unsaved
  }

  func cards(_ kind: DTHCardKind) -> [String: Data] {
    (try? DTHCardsFile(folder: folder, kind: kind).read()) ?? unsaved[kind] ?? [:]
  }

  /// What the client has to hold for the server's files: the local card, otherwise the server's own, which would lose
  /// to the snapshot inside the client library if it were not registered.
  static func registrations(files: [String], cards: [String: Data], server: [String: Data]) -> [ModelSpec] {
    files.compactMap { cards[$0] ?? server[$0] }.compactMap { ModelSpec(json: $0) }
  }

  /// The server's LoRA metadata with the local cards in place of its entries.
  static func loraMetadata(echo: Data, cards: [String: Data]) -> Data {
    guard !cards.isEmpty else { return echo }
    var entries = (try? JSONSerialization.jsonObject(with: echo)) as? [[String: Any]] ?? []
    entries.removeAll { ($0["file"] as? String).map { cards[$0] != nil } ?? false }
    for file in cards.keys.sorted() {
      if let entry = (try? JSONSerialization.jsonObject(with: cards[file]!)) as? [String: Any] { entries.append(entry) }
    }
    return (try? JSONSerialization.data(withJSONObject: entries)) ?? echo
  }

  /// The specification of each LoRA of a job, so the request carries it whole, with its `modifier`; those the user
  /// marked as edit get `modifier: kontext` when they have none.
  func loraSpecs(for files: [String], edit: Set<String>) -> [ModelSpec] {
    let all = cards(.loras)
    return files.compactMap { file in
      guard let card = all[file] else { return nil }
      return ModelSpec(json: edit.contains(file) ? Self.markedAsEdit(card) ?? card : card)
    }
  }

  /// The LoRA's specification with `modifier: kontext` when it has none (or `none`): the user's category "edit" says
  /// the LoRA takes reference images, which for the engine is that modifier. Another modifier is the file's own choice
  /// and stays. Nil when nothing changes or the specification cannot be read.
  static func markedAsEdit(_ spec: Data) -> Data? {
    guard var json = (try? JSONSerialization.jsonObject(with: spec)) as? [String: Any] else { return nil }
    let current = (json["modifier"] as? String) ?? ""
    guard current.isEmpty || current == "none" else { return nil }
    json["modifier"] = "kontext"
    return try? JSONSerialization.data(withJSONObject: json)
  }
}
