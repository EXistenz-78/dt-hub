import Foundation
import HubKit

/// What the repository offers for one plug-in.
public enum PluginCatalogState: Equatable, Sendable {
  case notInstalled
  /// Installed, and the repository has a newer version.
  case updatable(installed: String)
  /// Installed at the repository's version or a newer one.
  case upToDate(installed: String)
  /// Made for a plug-in contract this app does not know.
  case needsNewerApp
}

public struct PluginCatalogRow: Identifiable, Equatable, Sendable {
  public let item: ReleaseItem
  public let state: PluginCatalogState
  public var id: String { item.id }
}

/// One line of Preferences › Plug-ins: installed, offered by the repository, or both.
public struct PluginListRow: Identifiable, Equatable, Sendable {
  public let id: String
  public let name: String
  /// Nil when the plug-in is not installed.
  public let entry: PluginEntry?
  /// Nil when the repository does not list it (or was not read).
  public let catalog: PluginCatalogRow?
}

/// Preferences › Plug-ins: what the repository offers and the one list that shows it with what is installed.
public enum PluginCatalog {
  public static func rows(
    plugins: [ReleaseItem], installed: [String: String], supportedContracts: Set<Int>
  ) -> [PluginCatalogRow] {
    plugins.map { item in
      let state: PluginCatalogState
      if let current = installed[item.id], !(PluginVersion(item.version) > PluginVersion(current)) {
        state = .upToDate(installed: current)
      } else if !(item.contract.map(supportedContracts.contains) ?? true) {
        state = .needsNewerApp
      } else if let current = installed[item.id] {
        state = .updatable(installed: current)
      } else {
        state = .notInstalled
      }
      return PluginCatalogRow(item: item, state: state)
    }
    .sorted { $0.item.name.localizedStandardCompare($1.item.name) == .orderedAscending }
  }

  /// One row per plug-in, by name. A broken folder has no version, so it does not count as installed.
  public static func list(
    entries: [PluginEntry], repository: [ReleaseItem], supportedContracts: Set<Int>
  ) -> [PluginListRow] {
    let installed = entries.filter { !$0.id.hasPrefix("broken:") && !$0.version.isEmpty }
    let offered = rows(
      plugins: repository,
      installed: Dictionary(installed.map { ($0.id, $0.version) }, uniquingKeysWith: { first, _ in first }),
      supportedContracts: supportedContracts)
    let catalog = Dictionary(offered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let present = Set(entries.map(\.id))
    let all =
      entries.map { PluginListRow(id: $0.id, name: $0.name, entry: $0, catalog: catalog[$0.id]) }
      + offered.filter { !present.contains($0.id) }.map {
        PluginListRow(id: $0.id, name: $0.item.name, entry: nil, catalog: $0)
      }
    return all.sorted {
      let order = $0.name.localizedStandardCompare($1.name)
      return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
    }
  }
}
