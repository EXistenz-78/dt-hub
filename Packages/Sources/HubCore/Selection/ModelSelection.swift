import Foundation
import HubKit
import Observation

/// The model chosen in the header, kept across launches. The file is kept even when the
/// server does not have it, so reconnecting to the right server restores it.
@MainActor
@Observable
public final class ModelSelection {
  public private(set) var selectedFile: String?

  @ObservationIgnored private let defaults: UserDefaults
  static let key = "drawThings.selectedModel"

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    self.selectedFile = Self.normalized(defaults.string(forKey: Self.key))
  }

  /// Selects a model file; an empty name clears the selection.
  public func select(_ file: String) {
    selectedFile = Self.normalized(file)
    defaults.set(selectedFile, forKey: Self.key)
  }

  /// The user chose this model in the header: selects it, and, if it is another model than the one selected and
  /// the table knows it (by its file, then by its family), returns `parameters` with the recommended steps,
  /// guidance, sampler and shift (for an enabled video family, its video defaults instead; SeedVR2 also gets Color calibration). Nil when nothing about the parameters should change. Only the header's menu
  /// goes through here: a preset, the JSON editor, "resume parameters" and the restored session choose models
  /// with `select`, and keep their own values.
  public func choose(
    _ file: String, applyingTo parameters: GenerationParameters, from table: RecommendedSettings, in catalog: ModelCatalog
  ) -> GenerationParameters? {
    let previous = selectedFile
    select(file)
    guard file != previous else { return nil }
    let family = catalog.model(forFile: file)?.family
    if let video = VideoDefaults.applying(to: parameters, file: file, family: family) { return video }
    // Leaving a video model: its Hires fix (LTX) does not belong to an image model.
    let leavesVideo =
      previous.map { VideoFamilies.isEnabled(catalog.model(forFile: $0)?.family) } == true
      && !VideoFamilies.isEnabled(family)
    // LoRAs a saved default names that the server no longer has are left out (nil when the catalog is unknown).
    let installed: Set<String>? = catalog.fileCount == 0 ? nil : Set(catalog.loras.map(\.file))
    var result: GenerationParameters? = table.values(forFile: file, family: family).map {
      parameters.applying($0, installedLoRAs: installed)
    }
    if leavesVideo, (result ?? parameters).advanced.hiresFix {
      var reset = result ?? parameters
      reset.advanced.hiresFix = false
      result = reset
    }
    // SeedVR2 shifts tone and contrast unless the result is calibrated on the start image (SeedVR2's own pipeline
    // and SeedVR2-MLX always do it): choosing it turns Color calibration on; leaving it turns it off again, since on
    // another model's image-to-image it would pull the colors back to the start image.
    let entersSeedVR2 = Self.seedVR2Families.contains(family ?? "")
    let leavesSeedVR2 =
      !entersSeedVR2 && previous.flatMap { catalog.model(forFile: $0)?.family }.map(Self.seedVR2Families.contains) == true
    if entersSeedVR2 || leavesSeedVR2, (result ?? parameters).advanced.colorCalibration != entersSeedVR2 {
      var calibrated = result ?? parameters
      calibrated.advanced.colorCalibration = entersSeedVR2
      result = calibrated
    }
    return result
  }

  nonisolated static let seedVR2Families: Set<String> = ["seedvr2_3b", "seedvr2_7b"]

  /// An empty name means no model, as it does for RUN (`RunAvailability`).
  private static func normalized(_ file: String?) -> String? {
    guard let file, !file.isEmpty else { return nil }
    return file
  }

  /// The selected model as the catalog describes it; nil if none is selected or installed.
  public func selectedModel(in catalog: ModelCatalog) -> CatalogModel? {
    selectedFile.flatMap(catalog.model(forFile:))
  }
}
