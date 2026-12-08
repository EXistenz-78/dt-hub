import DTHubDesign
import HubCore
import HubKit
import SwiftUI

/// The text encoder and VAE of the chosen model, for the parts the Models tab gave alternatives to. It writes the same
/// choice as that tab; files are added and removed there.
struct ModelFilesCardView: View {
  let model: CatalogModel
  let parts: [ModelPart]
  let controller: GenerationController

  var body: some View {
    let missing = controller.modelSwap(for: model.file).missing
    DSCollapsibleCard(
      String(localized: "advanced.card.modelFiles"), systemImage: "puzzlepiece.extension",
      isExpanded: controller.cards.binding("advanced.modelFiles")
    ) {
      VStack(alignment: .leading, spacing: DS.rowGap) {
        ForEach(parts, id: \.self) { part in
          row(part)
          if let file = missing[part] {
            Text(verbatim: String(format: String(localized: "models.missing"), file))
              .font(.caption)
              .foregroundStyle(DS.remove)
          }
        }
      }
    }
  }

  private func row(_ part: ModelPart) -> some View {
    let store = controller.modelSwaps
    let original = part == .textEncoder ? model.details.textEncoder : model.details.autoencoder
    let label = part == .textEncoder
      ? String(localized: "models.row.textEncoder") : String(localized: "models.row.vae")
    let originalName = original ?? String(localized: "models.engineDefault")
    return CardRow(label: label) {
      // Empty stands for the original. Whole file names: the quantization is often the only difference.
      Picker(
        selection: Binding(
          get: { store.selected(model.file, part) ?? "" },
          set: { store.select($0.isEmpty ? nil : $0, for: model.file, part, original: original) })
      ) {
        Text(verbatim: "\(originalName) (\(String(localized: "models.original")))").tag("")
        ForEach(store.added(model.file, part, original: original), id: \.self) { file in
          Text(verbatim: file).tag(file)
        }
      } label: {
        EmptyView()
      }
      .labelsHidden()
      .accessibilityLabel(label)
      .help(store.selected(model.file, part) ?? originalName)
    }
  }
}
