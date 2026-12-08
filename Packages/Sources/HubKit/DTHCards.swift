import Foundation

/// DT Hub's own model and LoRA specifications, kept in the models folder: the server DT Hub starts reads only these.
public enum DTHCardKind: CaseIterable, Sendable {
  case models, loras

  public var fileName: String { self == .models ? "DTH_models.json" : "DTH_loras.json" }
  /// The Draw Things file the cards are imported from; DT Hub never writes it.
  public var originalName: String { self == .models ? "custom.json" : "custom_lora.json" }
}

public enum DTHCardsError: Error, Equatable {
  /// The file is there but cannot be read as a list.
  case unreadable(URL)
}

public struct DTHCardsFile: Sendable {
  public let url: URL

  public init(folder: URL, kind: DTHCardKind) {
    url = folder.appendingPathComponent(kind.fileName)
  }

  /// The cards of a list such as `custom.json`, by model file: entries without a `file` are skipped and the first of two
  /// wins. Nil when there is no file; a file that cannot be reached (a folder macOS refuses) is not "no file".
  public static func read(_ url: URL) throws -> [String: Data]? {
    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch CocoaError.fileReadNoSuchFile {
      return nil
    } catch {
      throw DTHCardsError.unreadable(url)
    }
    guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any]
    else { throw DTHCardsError.unreadable(url) }
    var cards: [String: Data] = [:]
    for case let entry as [String: Any] in list {
      guard let file = entry["file"] as? String, !file.isEmpty, cards[file] == nil,
        let json = try? JSONSerialization.data(withJSONObject: entry)
      else { continue }
      cards[file] = json
    }
    return cards
  }

  public func read() throws -> [String: Data]? { try Self.read(url) }

  private static let lock = NSRecursiveLock()

  /// Every read-change-write of a `DTH_` file goes through here: the import, the update, a removal and the copies of the
  /// server's cards write the same files from different threads.
  public static func exclusively<T>(_ body: () throws -> T) rethrows -> T {
    lock.lock()
    defer { lock.unlock() }
    return try body()
  }

  /// Writes the cards in the order of their files, keeping the previous content as `<name>.bak`.
  public func write(_ cards: [String: Data]) throws {
    let list = try cards.keys.sorted().map { try JSONSerialization.jsonObject(with: cards[$0]!) }
    let data = try JSONSerialization.data(withJSONObject: list, options: [.prettyPrinted, .withoutEscapingSlashes])
    let manager = FileManager.default
    if manager.fileExists(atPath: url.path) {
      let backup = url.appendingPathExtension("bak")
      try? manager.removeItem(at: backup)
      try manager.copyItem(at: url, to: backup)
    }
    try data.write(to: url, options: .atomic)
  }
}
