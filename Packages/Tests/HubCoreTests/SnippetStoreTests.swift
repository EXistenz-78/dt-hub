import Foundation
import HubKit
import Testing

@testable import HubCore

@MainActor
struct SnippetStoreTests {
  func file() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("SN-\(UUID())").appendingPathComponent("snippets.json")
  }

  func names(_ store: SnippetStore, in group: UUID? = nil) -> [String] { store.snippets(in: group).map(\.name) }

  @Test func savedSnippetsAreReadBack() {
    let url = file()
    let store = SnippetStore(fileURL: url)
    #expect(store.save(name: "  ora blu ", text: "blue hour light\nsoft"))
    let again = SnippetStore(fileURL: url)
    #expect(names(again) == ["ora blu"])
    #expect(again.snippets(in: nil).first?.text == "blue hour light\nsoft")
  }

  @Test func anEmptyNameOrTextIsRefused() {
    let store = SnippetStore(fileURL: file())
    #expect(!store.save(name: " ", text: "x"))
    #expect(!store.save(name: "x", text: " \n"))
    #expect(names(store).isEmpty)
  }

  @Test func editingKeepsTheIdAndTheGroup() throws {
    let store = SnippetStore(fileURL: file())
    let group = try #require(store.addGroup(name: "Luci"))
    store.save(name: "a", text: "1")
    let id = try #require(store.snippets(in: nil).first?.id)
    store.move(id: id, to: group)
    #expect(store.save(name: "b", text: "2", editing: id))
    #expect(store.snippets(in: group) == [Snippet(id: id, name: "b", text: "2", groupID: group)])
    #expect(names(store).isEmpty)
  }

  @Test func snippetsAndGroupsAreInAlphabeticalOrder() {
    let store = SnippetStore(fileURL: file())
    for name in ["zeta", "Alfa", "beta 10", "beta 2"] { store.save(name: name, text: "x") }
    #expect(names(store) == ["Alfa", "beta 2", "beta 10", "zeta"])
    store.addGroup(name: "Obiettivi")
    store.addGroup(name: "luci")
    #expect(store.groups.map(\.name) == ["luci", "Obiettivi"])
  }

  @Test func deletingAGroupKeepsItsSnippets() throws {
    let store = SnippetStore(fileURL: file())
    let group = try #require(store.addGroup(name: "Luci"))
    store.save(name: "a", text: "1")
    store.move(id: try #require(store.snippets(in: nil).first?.id), to: group)
    store.deleteGroup(id: group)
    #expect(store.groups.isEmpty)
    #expect(names(store) == ["a"])
  }

  @Test func collapsingAndRenamingAreKept() throws {
    let url = file()
    let store = SnippetStore(fileURL: url)
    let group = try #require(store.addGroup(name: "Luci"))
    #expect(store.addGroup(name: "  ") == nil)
    store.setCollapsed(true, group: group)
    store.renameGroup(id: group, to: "Luce")
    store.renameGroup(id: group, to: " ")
    #expect(SnippetStore(fileURL: url).groups == [SnippetGroup(id: group, name: "Luce", isCollapsed: true)])
  }

  @Test func aDeletedSnippetIsGone() throws {
    let url = file()
    let store = SnippetStore(fileURL: url)
    store.save(name: "a", text: "1")
    store.delete(id: try #require(store.snippets(in: nil).first?.id))
    #expect(names(SnippetStore(fileURL: url)).isEmpty)
  }

  @Test func aBrokenFileIsPutAsideNotOverwritten() throws {
    let url = file()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{ not json".utf8).write(to: url)
    let store = SnippetStore(fileURL: url)
    #expect(names(store).isEmpty)
    store.save(name: "a", text: "1")
    let kept = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
      .filter { $0.hasPrefix("snippets.broken-") }
    #expect(kept.count == 1)
    let aside = url.deletingLastPathComponent().appendingPathComponent(try #require(kept.first))
    #expect(try String(contentsOf: aside, encoding: .utf8) == "{ not json")
  }

  @Test func anUnreadableElementDoesNotLoseTheOthers() throws {
    let url = file()
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let json = """
      {"groups": [{"name": 7}], "snippets": [{"name": "a", "text": "1", "groupID": "\(UUID())"}, {"text": 3}]}
      """
    try Data(json.utf8).write(to: url)
    let store = SnippetStore(fileURL: url)
    // The group it named is not there: the snippet is shown without a group.
    #expect(names(store) == ["a"])
    store.save(name: "b", text: "2")
    // Something was skipped: the file as it was is kept beside the new one.
    let kept = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
      .filter { $0.hasPrefix("snippets.broken-") }
    #expect(kept.count == 1)
  }
}
