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
