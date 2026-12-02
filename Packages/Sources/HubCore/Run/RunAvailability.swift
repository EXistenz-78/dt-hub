import HubKit

/// Why RUN is disabled (spec §7, §10).
public enum RunBlocker: Equatable, Sendable {
  case notConnected
  case noModelSelected
  /// The server answers but lists no files: its "Model browsing" option is off.
  case modelBrowsingDisabled
  /// The selected model is not installed on the connected server.
  case modelNotOnServer
  /// The chosen model only works on a start image (Kandinsky ImageSR) and the Control tab has none.
  case needsStartImage
}

public enum RunAvailability {
  /// The reason RUN cannot start, or nil when it can. The connection is checked first,
  /// because without it the catalog is empty anyway.
  public static func blocker(
    connection: ConnectionStatus, selectedModel: String?, catalog: ModelCatalog
  ) -> RunBlocker? {
    guard connection == .connected else { return .notConnected }
    guard !catalog.isModelBrowsingDisabled else { return .modelBrowsingDisabled }
    guard let selectedModel, !selectedModel.isEmpty else { return .noModelSelected }
    guard catalog.model(forFile: selectedModel) != nil else { return .modelNotOnServer }
    return nil
  }

  /// The reason the Control tab's inputs keep RUN from starting with this family, or nil. Kandinsky ImageSR enlarges a
  /// start image: without one there is nothing to send (spec 2026-12-02, plan Review Focus 3).
  public static func inputBlocker(family: String?, hasStartImage: Bool) -> RunBlocker? {
    family == KandinskySR.family && !hasStartImage ? .needsStartImage : nil
  }
}
