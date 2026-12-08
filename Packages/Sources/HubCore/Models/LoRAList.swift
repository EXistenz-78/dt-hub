import Foundation
import HubKit
import Observation

/// The list of the LoRA card of the Models tab: every card of `DTH_loras.json`, by the family it was made for.
public enum LoRAList {
  public struct Item: Equatable, Sendable, Identifiable {
    public var id: String { file }
    public let file: String
    public let name: String
  }

  public struct Group: Equatable, Sendable {
    /// Nil groups the LoRAs whose card names no family.
    public let family: String?
    public let loras: [Item]
  }

  /// Families by name, the unknown one last; LoRAs by name. The search looks at names, files and families.
  public static func groups(_ cards: [String: Data], query: String) -> [Group] {
    let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
    var families: [String: [Item]] = [:]
    for (file, data) in cards {
      let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      let name = (json?["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? file
      let family = json?["version"] as? String ?? ""
      guard wanted.isEmpty || [name, file, family].contains(where: { $0.localizedCaseInsensitiveContains(wanted) })
      else { continue }
      families[family, default: []].append(Item(file: file, name: name))
    }
    let ordered = families.keys.sorted { first, second in
      if first.isEmpty || second.isEmpty { return second.isEmpty }
      return first.localizedStandardCompare(second) == .orderedAscending
    }
    return ordered.map { family in
      Group(
        family: family.isEmpty ? nil : family,
        loras: families[family]!.sorted {
          let order = $0.name.localizedStandardCompare($1.name)
          return order == .orderedSame ? $0.file < $1.file : order == .orderedAscending
        })
    }
  }
}

/// The cards the LoRA card shows and what is open in it. It outlives the tab's view.
@MainActor @Observable
public final class LoRAListState {
  public private(set) var cards: [String: Data] = [:]
  public var query = ""
  private var opened: Set<String> = []

  public init() {}

  /// A file that is missing or cannot be read shows nothing.
  public func reload(folder: URL) {
    cards = (try? DTHCardsFile(folder: folder, kind: .loras).read()) ?? [:]
  }

  /// Closed until the user opens them; a search opens every section.
  public func isOpen(_ group: LoRAList.Group) -> Bool {
    !query.trimmingCharacters(in: .whitespaces).isEmpty || opened.contains(group.family ?? "")
  }

  public func toggle(_ group: LoRAList.Group) {
    let family = group.family ?? ""
    if opened.remove(family) == nil { opened.insert(family) }
  }
}
