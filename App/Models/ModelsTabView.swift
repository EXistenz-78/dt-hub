import DTHubDesign
import HubCore
import HubKit
import SwiftUI

/// The Models tab: every installed model by family, each a card that opens to show its files and to give it another
/// text encoder or VAE. One card is open at a time.
struct ModelsTabView: View {
  let generation: GenerationController
  let connection: DrawThingsConnection

  private var state: ModelsListState { generation.modelsList }

  var body: some View {
    HStack(spacing: DS.rowGap) {
      VStack(alignment: .leading, spacing: DS.rowGap) {
        models
        ModelConverterButton()
      }
      // Only for the server DT Hub starts: its LoRA cards are in a folder of this Mac.
      if let folder = connection.localModelsFolder {
        LoRACardView(folder: folder, generation: generation, connection: connection)
      }
    }
    // The tab frame leaves 4 points at the top and sides of its content, none at the bottom.
    .padding(.bottom, 4)
    // The lists a version before kept by model become shared once the catalog says each model's original files.
    .task(id: connection.monitor.catalog.models) { generation.modelSwaps.share(connection.monitor.catalog.models) }
  }

  private var models: some View {
    @Bindable var state = generation.modelsList
    return VStack(spacing: 0) {
      DSPanelHeader(icon: "document.badge.gearshape.fill", title: String(localized: "tab.models"))
      VStack(alignment: .leading, spacing: DS.rowGap) {
        HStack(spacing: DS.controlGap) {
          // The server's built-in cards come before the public lists, so the update waits for its answer.
          if connection.localModelsFolder != nil {
            CardsUpdateButton(kind: .models, connection: connection)
              .disabled(connection.monitor.status != .connected)
          }
          Spacer(minLength: 0)
          TextField("models.search", text: $state.query)
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 320)
        }
        list
      }
      .padding(DS.panelPadding)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .dsPanel()
  }

  @ViewBuilder private var list: some View {
    let catalog = connection.monitor.catalog
    let groups = ModelsList.groups(
      catalog.models, currentFile: connection.selection.selectedFile, query: state.query)
    if groups.isEmpty {
      Text(state.query.isEmpty ? "models.empty" : "models.noResults")
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(groups, id: \.family) { group in
              section(group)
              if state.isOpen(group, query: state.query) {
                ForEach(group.models) { model in
                  ModelCardView(model: model, generation: generation, connection: connection)
                    .id(model.file)
                }
              }
            }
          }
          .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        // Coming back to the tab, the card opened last is at the top again.
        .task {
          guard let file = state.lastOpened else { return }
          try? await Task.sleep(for: .milliseconds(60))
          proxy.scrollTo(file, anchor: .top)
        }
      }
    }
  }

  private func section(_ group: ModelsList.Group) -> some View {
    let isOpen = state.isOpen(group, query: state.query)
    let name = group.family ?? String(localized: "models.unknownFamily")
    let title = group.isCurrent ? name + " · " + String(localized: "models.current") : name
    return Button {
      withAnimation(.easeInOut(duration: 0.15)) { state.toggle(group) }
    } label: {
      HStack(spacing: 4) {
        Image(systemName: isOpen ? "chevron.down" : "chevron.right")
          .font(.caption2.weight(.semibold))
          .frame(width: 10)
          .accessibilityHidden(true)
        Text(verbatim: title).font(.caption.weight(.semibold))
        Text(verbatim: "· \(group.models.count)").font(.caption).monospacedDigit()
        Spacer(minLength: 0)
      }
      .foregroundStyle(.secondary)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!state.query.isEmpty)
    .padding(.top, DS.controlGap)
    .accessibilityLabel(title)
  }
}
