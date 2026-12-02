import Foundation
import HubKit

/// What the repository card offers for one plug-in.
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

/// The rows of Preferences › Plug-ins › «Disponibili nel repository».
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
}
