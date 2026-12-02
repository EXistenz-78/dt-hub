import HubKit

/// Whether the current model counts as an Edit model: the model itself is one (its specification says so, or it is
/// SeedVR2), or one of
/// the selected LoRAs is of category `edit` in the catalog and is sent with the model's family (`LoRAStatus.usable`).
/// A LoRA the catalog does not know, or one made for another family (kept in the card, never sent), does not count.
/// With no model the family is unknown, as in the LoRA card: any LoRA the catalog knows counts.
public enum EditModel {
  public static func isEdit(model: CatalogModel?, loras: [LoRASelection], catalog: ModelCatalog) -> Bool {
    if model?.capabilities.isEditModel == true { return true }
    // SeedVR2 is an upscaler: it changes the start image as a whole, like an edit model (strength 100%).
    // Kandinsky ImageSR 2.0 is one too, but it is not in `seedVR2Families`: it shifts no colors, so no calibration.
    if let family = model?.family, ModelSelection.seedVR2Families.contains(family) || family == KandinskySR.family {
      return true
    }
    let editFiles = Set(catalog.loras.filter { $0.category == "edit" }.map(\.file))
    return loras.contains {
      editFiles.contains($0.file) && catalog.status(of: $0, family: model?.family) == .usable
    }
  }
}
