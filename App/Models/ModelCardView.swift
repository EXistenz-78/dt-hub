import DTHubDesign
import HubCore
import HubKit
import SwiftUI

/// One model: closed, its name, kind of editing and native size; open, its files with their sizes, the menus of the
/// text encoder and the VAE, and what its specification says about it. A card with another file than the original, or
/// with a chosen file that is missing, is lit.
struct ModelCardView: View {
  let model: CatalogModel
  let generation: GenerationController
  let connection: DrawThingsConnection

  private var state: ModelsListState { generation.modelsList }
  private var isOpen: Bool { state.openFile == model.file }
  private var details: ModelDetails { model.details }

  var body: some View {
    let resolved = generation.modelSwap(for: model.file)
    let tint: Color? = !resolved.missing.isEmpty ? DS.remove : resolved.swap != nil ? DS.accent : nil
    VStack(alignment: .leading, spacing: DS.rowGap) {
      header
      if isOpen { opened(resolved) }
    }
    .padding(10)
    .background(
      RoundedRectangle(cornerRadius: DS.boxRadius, style: .continuous)
        .fill(tint.map { AnyShapeStyle($0.opacity(0.16)) } ?? AnyShapeStyle(.background.opacity(isOpen ? 0.35 : 0.15)))
    )
    .overlay(
      RoundedRectangle(cornerRadius: DS.boxRadius, style: .continuous)
        .strokeBorder(tint ?? Color.primary.opacity(isOpen ? 0.2 : 0), lineWidth: tint == nil ? 1 : 1.5)
    )
  }

  private var header: some View {
    Button {
      withAnimation(.easeInOut(duration: 0.15)) { state.toggle(model: model.file) }
    } label: {
      HStack(spacing: DS.controlGap) {
        Text(verbatim: model.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
        if let modifier { Text(verbatim: modifier).font(.caption2).foregroundStyle(.secondary) }
        Spacer(minLength: DS.controlGap)
        if let size = details.nativeSize {
          Text(verbatim: "\(size) px").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
          .font(.caption2)
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private var modifier: String? {
    details.modifier.map { raw in
      switch raw {
      case "kontext": "Kontext"
      case "kontext_kv": "Kontext KV"
      default: raw
      }
    }
  }

  @ViewBuilder private func opened(_ resolved: (swap: ModelSwap?, missing: [ModelPart: String])) -> some View {
    VStack(alignment: .leading, spacing: DS.controlGap) {
      fileRow("models.row.model", file: model.file) { fileName(model.file) }
      partRow("models.row.textEncoder", .textEncoder, original: details.textEncoder, resolved: resolved)
      partRow("models.row.vae", .vae, original: details.autoencoder, resolved: resolved)
      ForEach(details.extraEncoders, id: \.self) { file in
        fileRow("models.row.extraEncoder", file: file) { fileName(file) }
      }
    }
    Divider()
    VStack(alignment: .leading, spacing: 4) {
      if let size = details.nativeSize { info("models.nativeSize") { Text(verbatim: "\(size) × \(size) px") } }
      if let modifier { info("models.modification") { Text(verbatim: modifier) } }
      if let url = details.pageURL {
        info("models.page") { Link(destination: url) { Text(verbatim: url.absoluteString).lineLimit(1) } }
      }
      if let author = details.author { info("models.author") { Text(verbatim: author) } }
    }
    if let note = details.note {
      DisclosureGroup("models.note") {
        Text(markdown(note))
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.top, 4)
      }
      // The note comes from a file of the models folder: only web pages open from it.
      .environment(\.openURL, OpenURLAction { $0.scheme == "https" ? .systemAction : .discarded })
    }
  }

  private func markdown(_ text: String) -> AttributedString {
    (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
      ?? AttributedString(text)
  }

  private func info<Value: View>(_ label: LocalizedStringKey, @ViewBuilder value: () -> Value) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: DS.controlGap) {
      Text(label).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
      value().textSelection(.enabled)
      Spacer(minLength: 0)
    }
    .font(.callout)
  }

  private func fileName(_ file: String) -> some View {
    Text(verbatim: file)
      .font(.system(.callout, design: .monospaced))
      .lineLimit(1)
      .truncationMode(.middle)
      .textSelection(.enabled)
      .help(file)
  }

  /// A row: what it is, the file (or the control that picks it) and the room it takes.
  private func fileRow<Content: View>(
    _ label: LocalizedStringKey, file: String?, @ViewBuilder content: () -> Content
  ) -> some View {
    let bytes = file.flatMap { ModelFileSizes.bytes(of: $0, in: connection.localModelsFolder) }
    return HStack(spacing: DS.controlGap) {
      Text(label).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
      content()
      Spacer(minLength: DS.controlGap)
      Text(verbatim: bytes.map { Int64($0).formatted(.byteCount(style: .file)) } ?? "—")
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }
  }

  private func partRow(
    _ label: LocalizedStringKey, _ part: ModelPart, original: String?,
    resolved: (swap: ModelSwap?, missing: [ModelPart: String])
  ) -> some View {
    let swapped = part == .textEncoder ? resolved.swap?.textEncoder : resolved.swap?.autoencoder
    let chosen = generation.modelSwaps.selected(model.file, part)
    return VStack(alignment: .leading, spacing: 2) {
      fileRow(label, file: swapped ?? original) {
        ModelFileMenu(
          model: model, part: part, original: original, store: generation.modelSwaps,
          addable: connection.monitor.catalog.addableFiles)
        if chosen != nil {
          DSIconButton(String(localized: "models.revert"), systemImage: "arrow.uturn.backward", tint: DS.accent) {
            generation.modelSwaps.revert(model.file, part)
          }
        }
      }
      if let missing = resolved.missing[part] {
        Text(verbatim: String(format: String(localized: "models.missing"), missing))
          .font(.caption)
          .foregroundStyle(DS.remove)
          .padding(.leading, 138)
      }
    }
  }
}
