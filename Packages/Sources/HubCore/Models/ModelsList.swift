import Foundation
import HubKit
import Observation

/// The list of the Models tab: the installed models by family, filtered by what is searched.
public enum ModelsList {
  public struct Group: Equatable, Sendable {
    /// Nil groups the models whose family is unknown.
    public let family: String?
    /// The family of the model chosen for the Run.
    public let isCurrent: Bool
    public let models: [CatalogModel]
  }

  /// The chosen model's family first, then the others by name, the unknown one last; models by name. The search looks
  /// at names, families and file names. Models of the cloud are not installed: they are left out.
  public static func groups(_ models: [CatalogModel], currentFile: String?, query: String) -> [Group] {
    let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let installed = models.filter { !$0.isRemote }
    let current = installed.first { $0.file == currentFile }
    let found = installed.filter { model in
      wanted.isEmpty
        || ([model.name, model.family ?? "", model.file, model.details.textEncoder ?? "", model.details.autoencoder ?? ""]
          + model.details.extraEncoders).contains { $0.localizedCaseInsensitiveContains(wanted) }
    }
    let grouped = ModelCatalog(models: found, loras: [], fileCount: 0).modelsByFamily.map {
      Group(family: $0.family, isCurrent: current != nil && $0.family == current?.family, models: $0.models)
    }
    return grouped.filter(\.isCurrent) + grouped.filter { !$0.isCurrent }
  }
}

/// What is open in the Models tab. It outlives the tab's view, so coming back finds it as it was.
@MainActor @Observable
public final class ModelsListState {
  /// The one open card.
  public private(set) var openFile: String?
  /// The card opened last: the list goes back to it.
  public private(set) var lastOpened: String?
  public var query = ""
  /// The sections the user opened or closed, by family ("" for the unknown one).
  private var sections: [String: Bool] = [:]

  public init() {}

  public func toggle(model file: String) {
    openFile = openFile == file ? nil : file
    lastOpened = file
  }

  /// The chosen model's family is open until the user says otherwise; a search opens every section.
  public func isOpen(_ group: ModelsList.Group, query: String) -> Bool {
    !query.trimmingCharacters(in: .whitespaces).isEmpty || sections[group.family ?? ""] ?? group.isCurrent
  }

  public func toggle(_ group: ModelsList.Group) {
    sections[group.family ?? ""] = !isOpen(group, query: "")
  }
}
