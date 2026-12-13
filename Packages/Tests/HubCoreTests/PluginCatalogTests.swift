import Foundation
import Testing

@testable import HubCore

struct PluginCatalogTests {
  static func item(_ id: String, _ name: String, _ version: String, contract: Int? = 1) -> ReleaseItem {
    ReleaseItem(
      id: id, name: name, version: version, asset: "\(id).zip", sha256: String(repeating: "a", count: 64), size: 1,
      contract: contract)
  }

  static func state(_ item: ReleaseItem, installed: [String: String] = [:]) -> PluginCatalogState? {
    PluginCatalog.rows(plugins: [item], installed: installed, supportedContracts: [1]).first?.state
  }

  @Test func aPluginNotInstalledCanBeInstalled() {
    #expect(Self.state(Self.item("a", "A", "2")) == .notInstalled)
  }

  @Test func anOlderOneCanBeUpdated() {
    #expect(Self.state(Self.item("a", "A", "2"), installed: ["a": "1"]) == .updatable(installed: "1"))
  }

  @Test func theSameOrANewerOneIsLeftAlone() {
    #expect(Self.state(Self.item("a", "A", "2"), installed: ["a": "2"]) == .upToDate(installed: "2"))
    #expect(Self.state(Self.item("a", "A", "2"), installed: ["a": "3"]) == .upToDate(installed: "3"))
  }

  @Test func anUnsupportedContractNeedsANewerApp() {
    #expect(Self.state(Self.item("a", "A", "2", contract: 9)) == .needsNewerApp)
    #expect(Self.state(Self.item("a", "A", "2", contract: 9), installed: ["a": "1"]) == .needsNewerApp)
    #expect(Self.state(Self.item("a", "A", "2", contract: 9), installed: ["a": "2"]) == .upToDate(installed: "2"))
  }

  @Test func noContractMeansSupported() {
    #expect(Self.state(Self.item("a", "A", "2", contract: nil)) == .notInstalled)
  }

  @Test func rowsAreSortedByName() {
    let rows = PluginCatalog.rows(
      plugins: [Self.item("l", "LoRA Advisor", "1"), Self.item("b", "Batch Plus", "1")], installed: [:],
      supportedContracts: [1])
    #expect(rows.map(\.id) == ["b", "l"])
  }
}

@MainActor
struct PluginListTests {
  static func entry(_ id: String, _ name: String, _ version: String) -> PluginEntry {
    PluginEntry(
      id: id, url: URL(filePath: "/tmp/\(id)"), name: name, version: version, state: .off, isActive: false, manifest: nil)
  }

  static func list(_ entries: [PluginEntry], _ repository: [ReleaseItem]) -> [PluginListRow] {
    PluginCatalog.list(entries: entries, repository: repository, supportedContracts: [1])
  }

  @Test func anInstalledPluginOfTheRepositoryIsOneRow() {
    let rows = Self.list([Self.entry("a", "A", "1")], [PluginCatalogTests.item("a", "A", "2")])
    #expect(rows.count == 1)
    #expect(rows[0].entry?.version == "1")
    #expect(rows[0].catalog?.state == .updatable(installed: "1"))
  }

  @Test func installedAndAvailableShareOneAlphabeticalOrder() {
    let rows = Self.list(
      [Self.entry("m", "Mine", "1"), Self.entry("c", "Canvas", "1")],
      [PluginCatalogTests.item("b", "Batch Plus", "1"), PluginCatalogTests.item("r", "Refocus", "1")])
    #expect(rows.map(\.name) == ["Batch Plus", "Canvas", "Mine", "Refocus"])
    #expect(rows.map { $0.entry != nil } == [false, true, true, false])
  }

  @Test func withoutARepositoryTheInstalledOnesStay() {
    let rows = Self.list([Self.entry("a", "A", "1")], [])
    #expect(rows.map(\.id) == ["a"])
    #expect(rows[0].catalog == nil)
  }

  @Test func aBrokenFolderDoesNotCountAsInstalled() {
    let rows = Self.list([Self.entry("broken:/x/a", "a", "")], [PluginCatalogTests.item("a", "A", "2")])
    #expect(rows.count == 2)
    #expect(rows.first { $0.id == "a" }?.catalog?.state == .notInstalled)
  }
}
