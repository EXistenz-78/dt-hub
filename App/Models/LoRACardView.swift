import DTHubDesign
import HubCore
import HubKit
import SwiftUI

/// The LoRA card of the Models tab: every card of `DTH_loras.json` by family, each with its name and the trash.
struct LoRACardView: View {
  let folder: URL
  let generation: GenerationController
  let connection: DrawThingsConnection

  @State private var removal: Removal?
  @State private var removalError: String?

  private struct Removal {
    let name: String
    let plan: LoRARemoval.Plan
  }

  private var state: LoRAListState { generation.lorasList }

  var body: some View {
    @Bindable var state = generation.lorasList
    VStack(spacing: 0) {
      DSPanelHeader(icon: "puzzlepiece.extension.fill", title: String(localized: "loras.title"))
        .overlay(alignment: .trailing) {
          CardsUpdateButton(kind: .loras, connection: connection) { generation.lorasList.reload(folder: folder) }
            .padding(.trailing, DS.panelPadding)
        }
      VStack(alignment: .leading, spacing: DS.rowGap) {
        TextField("models.search", text: $state.query)
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 320)
          .frame(maxWidth: .infinity, alignment: .trailing)
        list
      }
      .padding(DS.panelPadding)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .dsPanel()
    // The first launch fills the cards while the server is asked: they are read again when its answer changes.
    .task(id: connection.monitor.catalog) { generation.lorasList.reload(folder: folder) }
    .alert(
      String(format: String(localized: "loras.delete.title"), removal?.name ?? ""),
      isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal
    ) { removal in
      Button(removal.plan.trashesFile ? "models.delete.confirm" : "loras.delete.remove", role: .destructive) {
        perform(removal.plan)
      }
      Button("models.delete.cancel", role: .cancel) {}
    } message: { removal in
      Text(verbatim: summary(removal.plan))
    }
    .alert(
      "loras.delete.failed",
      isPresented: Binding(get: { removalError != nil }, set: { if !$0 { removalError = nil } })
    ) {
    } message: {
      Text(verbatim: removalError ?? "")
    }
  }

  @ViewBuilder private var list: some View {
    let groups = LoRAList.groups(state.cards, query: state.query)
    if groups.isEmpty {
      Text(state.query.isEmpty ? "loras.empty" : "loras.noResults")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    } else {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 4) {
          ForEach(groups, id: \.family) { group in
            section(group)
            if state.isOpen(group) {
              ForEach(group.loras) { row($0) }
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    }
  }

  private func section(_ group: LoRAList.Group) -> some View {
    let isOpen = state.isOpen(group)
    let name = group.family ?? String(localized: "models.unknownFamily")
    return Button {
      withAnimation(.easeInOut(duration: 0.15)) { state.toggle(group) }
    } label: {
      HStack(spacing: 4) {
        Image(systemName: isOpen ? "chevron.down" : "chevron.right")
          .font(.caption2.weight(.semibold))
          .frame(width: 10)
          .accessibilityHidden(true)
        Text(verbatim: name).font(.caption.weight(.semibold))
        Text(verbatim: "· \(group.loras.count)").font(.caption).monospacedDigit()
        Spacer(minLength: 0)
      }
      .foregroundStyle(.secondary)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!state.query.isEmpty)
    .padding(.top, DS.controlGap)
    .accessibilityLabel(name)
  }

  private func row(_ lora: LoRAList.Item) -> some View {
    HStack(spacing: DS.controlGap) {
      Text(verbatim: lora.name).lineLimit(1).truncationMode(.middle).help(lora.file)
      Spacer(minLength: DS.controlGap)
      DSIconButton(String(localized: "loras.delete"), systemImage: "trash", tint: DS.remove) {
        do {
          removal = Removal(name: lora.name, plan: try LoRARemoval.plan(for: lora.file, in: folder))
        } catch {
          removalError = message(error)
        }
      }
      .disabled(connection.isImageWorkActive())
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(
      RoundedRectangle(cornerRadius: DS.boxRadius, style: .continuous).fill(.background.opacity(0.15)))
  }

  private func perform(_ plan: LoRARemoval.Plan) {
    do {
      try LoRARemoval.perform(plan, in: folder)
    } catch {
      removalError = message(error)
    }
    state.reload(folder: folder)
    Task { await connection.monitor.refresh() }
  }

  private func summary(_ plan: LoRARemoval.Plan) -> String {
    let key: String.LocalizationValue =
      plan.trashesFile ? "loras.delete.trashed" : plan.isUsedByModel ? "loras.delete.kept" : "loras.delete.missing"
    return String(format: String(localized: key), plan.file)
  }

  private func message(_ error: any Error) -> String {
    error is ModelRemoval.Failure ? String(localized: "models.delete.unreadable") : error.localizedDescription
  }
}
