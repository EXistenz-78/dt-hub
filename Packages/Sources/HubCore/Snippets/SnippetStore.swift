import Foundation
import HubKit
import Observation

/// The snippets of the drawer, the same in every project (`snippets.json` in Application Support).
@MainActor
@Observable
public final class SnippetStore {
  private var allSnippets: [Snippet] = []
  private var allGroups: [SnippetGroup] = []
  @ObservationIgnored private let fileURL: URL
  /// The file on disk holds something that could not be read: it is put aside before the first write over it.
  @ObservationIgnored private var keepsOldFile = false

  public static var defaultFileURL: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DT Hub", isDirectory: true)
      .appendingPathComponent("snippets.json")
  }

  public init(fileURL: URL) {
    self.fileURL = fileURL
    load()
  }

  public var groups: [SnippetGroup] { allGroups.sorted { Self.precedes($0.name, $1.name) } }

  /// The snippets of a group, or those in none (a group that is not there counts as none).
  public func snippets(in group: UUID?) -> [Snippet] {
    let known = Set(allGroups.map(\.id))
    return allSnippets
      .filter { snippet in snippet.groupID.flatMap { known.contains($0) ? $0 : nil } == group }
      .sorted { Self.precedes($0.name, $1.name) }
  }

  public func snippet(id: UUID) -> Snippet? { allSnippets.first { $0.id == id } }

  /// Adds a snippet, or rewrites the one being edited. False when the name or the text is empty.
  @discardableResult
  public func save(name: String, text: String, editing id: UUID? = nil) -> Bool {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    if let id, let index = allSnippets.firstIndex(where: { $0.id == id }) {
      allSnippets[index].name = name
      allSnippets[index].text = text
    } else {
      allSnippets.append(Snippet(name: name, text: text))
    }
    write()
    return true
  }

  public func delete(id: UUID) {
    allSnippets.removeAll { $0.id == id }
    write()
  }

  public func move(id: UUID, to group: UUID?) {
    guard let index = allSnippets.firstIndex(where: { $0.id == id }), allSnippets[index].groupID != group else { return }
    allSnippets[index].groupID = group
    write()
  }

  @discardableResult
  public func addGroup(name: String) -> UUID? {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return nil }
    let group = SnippetGroup(name: name)
    allGroups.append(group)
    write()
    return group.id
  }

  public func renameGroup(id: UUID, to name: String) {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, let index = allGroups.firstIndex(where: { $0.id == id }) else { return }
    allGroups[index].name = name
    write()
  }

  /// The group goes; its snippets stay, in no group.
  public func deleteGroup(id: UUID) {
    allGroups.removeAll { $0.id == id }
    for index in allSnippets.indices where allSnippets[index].groupID == id { allSnippets[index].groupID = nil }
    write()
  }

  public func setCollapsed(_ collapsed: Bool, group id: UUID) {
    guard let index = allGroups.firstIndex(where: { $0.id == id }) else { return }
    allGroups[index].isCollapsed = collapsed
    write()
  }

  // MARK: Private

  private static func precedes(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }

  /// An element that cannot be read is skipped, not the whole list.
  private struct Lenient<Value: Decodable>: Decodable {
    var value: Value?
    init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
  }

  private struct SavedLists: Decodable {
    var groups: [Lenient<SnippetGroup>]?
    var snippets: [Lenient<Snippet>]?
  }

  private struct Lists: Encodable {
    var groups: [SnippetGroup]
    var snippets: [Snippet]
  }

  private func load() {
    guard let data = try? Data(contentsOf: fileURL) else {
      keepsOldFile = FileManager.default.fileExists(atPath: fileURL.path)
      return
    }
    guard let saved = try? JSONDecoder().decode(SavedLists.self, from: data) else {
      keepsOldFile = true
      return
    }
    allGroups = (saved.groups ?? []).compactMap(\.value)
    allSnippets = (saved.snippets ?? []).compactMap(\.value)
    keepsOldFile = allGroups.count != (saved.groups?.count ?? 0) || allSnippets.count != (saved.snippets?.count ?? 0)
  }

  private func write() {
    do {
      try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      if keepsOldFile, FileManager.default.fileExists(atPath: fileURL.path) {
        let aside = fileURL.deletingLastPathComponent()
          .appendingPathComponent("snippets.broken-\(UUID().uuidString.prefix(8)).json")
        try FileManager.default.moveItem(at: fileURL, to: aside)
      }
      keepsOldFile = false
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
      try encoder.encode(Lists(groups: allGroups, snippets: allSnippets)).write(to: fileURL, options: .atomic)
    } catch {
      // A failed write loses the change at the next launch; the old file is never written over.
    }
  }
}
