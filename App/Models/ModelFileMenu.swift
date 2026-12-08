import DTHubDesign
import HubCore
import HubKit
import SwiftUI

/// The button of a text encoder or VAE row and its panel: the original, the alternatives of every model with that
/// original (each with the trash, which only takes it off the list, for all of them) and "Add a file…", which lists the server's files to pick from.
struct ModelFileMenu: View {
  let model: CatalogModel
  let part: ModelPart
  let original: String?
  let store: ModelSwapStore
  let addable: [String]

  @State private var isOpen = false
  @State private var adding = false
  @State private var search = ""

  private var chosen: String? { store.selected(model.file, part) }

  var body: some View {
    Button {
      adding = false
      search = ""
      isOpen.toggle()
    } label: {
      HStack(spacing: 4) {
        Text(verbatim: chosen ?? original ?? String(localized: "models.engineDefault"))
          .font(.system(.callout, design: .monospaced))
          .lineLimit(1)
          .truncationMode(.middle)
        Image(systemName: "chevron.down").font(.caption2)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 3)
      .background(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(chosen == nil ? AnyShapeStyle(Color.primary.opacity(0.08)) : AnyShapeStyle(DS.accent.opacity(0.3))))
    }
    .buttonStyle(.plain)
    .popover(isPresented: $isOpen, arrowEdge: .bottom) {
      Group {
        if adding { picker } else { choices }
      }
      .padding(10)
      .frame(width: 400)
    }
  }

  private var choices: some View {
    VStack(alignment: .leading, spacing: 4) {
      choice(original ?? String(localized: "models.engineDefault"), isChosen: chosen == nil, note: "models.original") {
        store.revert(model.file, part)
      }
      ForEach(store.added(model.file, part, original: original), id: \.self) { file in
        HStack(spacing: DS.controlGap) {
          choice(file, isChosen: chosen == file, note: nil) {
            store.select(file, for: model.file, part, original: original)
          }
          DSIconButton(String(localized: "models.removeFile"), systemImage: "trash", tint: DS.remove) {
            store.remove(file, from: model.file, part, original: original)
          }
        }
      }
      Divider().padding(.vertical, 2)
      Button("models.addFile") { adding = true }
        .buttonStyle(DSPillButtonStyle())
    }
  }

  private func choice(
    _ name: String, isChosen: Bool, note: LocalizedStringKey?, action: @escaping () -> Void
  ) -> some View {
    Button {
      action()
      isOpen = false
    } label: {
      HStack(spacing: 8) {
        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(isChosen ? DS.accent : Color.secondary)
        Text(verbatim: name).font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 4)
        if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(name)
  }

  private var picker: some View {
    let wanted = search.trimmingCharacters(in: .whitespaces)
    let listed = addable.filter {
      $0 != original && (wanted.isEmpty || $0.localizedCaseInsensitiveContains(wanted))
    }
    return VStack(alignment: .leading, spacing: DS.controlGap) {
      TextField("models.search", text: $search).textFieldStyle(.roundedBorder)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          if listed.isEmpty { Text("models.addFile.none").foregroundStyle(.secondary) }
          ForEach(listed, id: \.self) { file in
            choice(file, isChosen: chosen == file, note: nil) {
              store.add(file, to: model.file, part, original: original)
            }
            .padding(.vertical, 2)
          }
        }
      }
      .frame(height: 320)
    }
  }
}
