import AppKit
import HubCore
import HubKit
import SwiftUI

/// Header, tab bar, and the content of the selected tab (spec §7).
struct MainWindowView: View {
  let workspace: WorkspaceState
  let connection: DrawThingsConnection
  let generation: GenerationController
  let plugins: PluginRegistry
  let projects: ProjectManager
  let queueStore: QueueStore
  let queueRunner: QueueRunner
  let snippets: SnippetStore
  let updates: UpdateController
  @AppStorage(QueueSidebar.visibleKey) private var queueVisible = true
  @State private var snippetDraft = SnippetDraft()

  var body: some View {
    VStack(spacing: DS.panelPadding) {
      // The header and, beside it, the Results button as tall as the header.
      HStack(alignment: .top, spacing: DS.controlGap) {
        HeaderBar(connection: connection, generation: generation, plugins: plugins, projects: projects)
        ResultsEdgeButton(generation: generation)
      }
      .fixedSize(horizontal: false, vertical: true)
      ManagedServerBanner(connection: connection)
      UpdateBanner(controller: updates)
      HStack(alignment: .top, spacing: DS.panelPadding) {
        if queueVisible {
          LeftDrawer(
            queueStore: queueStore, queueRunner: queueRunner, generation: generation, snippets: snippets,
            draft: snippetDraft)
        }
        DSTabFrame {
          WorkspaceTabBar(
            workspace: workspace, plugins: plugins, control: generation.control,
            modelsBadge: {
              guard let file = connection.selection.selectedFile else { return false }
              let resolved = generation.modelSwap(for: file)
              return resolved.swap != nil || !resolved.missing.isEmpty
            })
        } content: {
          // The tab takes the space it is given, whatever is in it. Placed straight in the stacks, each stack around
          // it asked the tab its size more than once to share the space out, and a scroll view answers by laying out
          // everything it holds: the whole Generation tab was measured many times over at every change of a value
          // (a profile showed 0.35 s of layout for one press of a stepper). The clear color answers at once, and
          // the tab is laid out one time, in the space that is left.
          Color.clear.overlay { tabContent }
        }
      }
      // Without an open project there is nowhere to work: this sheet asks for one and cannot be dismissed.
      .sheet(isPresented: Binding(get: { projects.didStart && projects.current == nil }, set: { _ in })) {
        ProjectGateSheet(projects: projects)
      }
    }
    .padding(20)
    .frame(minWidth: 900, idealWidth: 1100, minHeight: 640, idealHeight: 820)
    .background(DSBackground())
    .background(DSWindowConfigurator())
    .background(WindowFrameKeeper(key: WindowFrameKeeper.mainKey, minSize: WindowFrameKeeper.mainMinSize))
    .tint(DS.accent)
    .overlay(alignment: .bottom) { PluginNoticeBanner(plugins: plugins) }
    .environment(plugins)
    .environment(plugins.contributions)
    .task { await projects.start() }
    // A project made or deleted in the Finder meanwhile.
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      projects.refresh()
    }
    .sheet(
      isPresented: Binding(
        get: { !plugins.contributions.conflicts.isEmpty }, set: { if !$0 { plugins.contributions.dismissConflicts() } })
    ) {
      ContributionConflictSheet(plugins: plugins)
    }
    // The values the plug-ins are told about are read in a view of its own: read here, every change of a parameter, of
    // the framing or of the results would work out this whole window again.
    .background(
      PluginContextFeeder(workspace: workspace, connection: connection, generation: generation, plugins: plugins))
    .onChange(of: plugins.activeTabs) { workspace.setPluginTabs(plugins.activeTabs) }
    // A model added to the models folder meanwhile: the plug-in hears about it when its tab is shown.
    .onChange(of: workspace.selectedTabID) { plugins.refreshContext() }
  }

  @ViewBuilder private var tabContent: some View {
    if let tabID = workspace.selectedTabID {
      WorkspaceTabContent(
        tabID: tabID, workspace: workspace, generation: generation, connection: connection, plugins: plugins)
    } else {
      // Every tab is in a window of its own.
      Text("tabs.allDetached").font(.callout).foregroundStyle(.secondary)
    }
  }
}

/// Tells the plug-ins where the app stands whenever what they are told about changes. It draws nothing: it is a view so
/// that reading the parameters, the Control tab's pictures and the results invalidates only this, not the window.
private struct PluginContextFeeder: View {
  let workspace: WorkspaceState
  let connection: DrawThingsConnection
  let generation: GenerationController
  let plugins: PluginRegistry

  /// What the plug-ins are told about: the model and its family, the start image, the Moodboard and the size.
  private var contextKey: PluginContextKey {
    let model = connection.selection.selectedModel(in: connection.monitor.catalog)
    let moodboard = generation.control.inputs.moodboard.filter(\.isOn).map { $0.id.uuidString }.joined(separator: ",")
    return PluginContextKey(
      model: model?.file, family: model?.family, isEditModel: model.map { EditModel.isEdit(model: $0, loras: generation.parameters.loras, catalog: connection.monitor.catalog) },
      startImageID: generation.control.inputs.image?.id.uuidString,
      moodboardIDs: moodboard, width: generation.parameters.width, height: generation.parameters.height,
      framingZoom: generation.control.inputs.framing.zoom, framingOffsetX: generation.control.inputs.framing.offsetX,
      framingOffsetY: generation.control.inputs.framing.offsetY,
      lastResultID: generation.session.results.first?.id.uuidString,
      customServer: connection.managed.mode == .managed && connection.managed.usesBundledServer())
  }

  var body: some View {
    let key = contextKey
    Color.clear
      .task(id: key) {
        // An empty list of models: the server is stopped or not reached yet, and the model chosen before still counts.
        plugins.updateContext(
          model: key.model, family: key.family, isEditModel: key.isEditModel, parameters: generation.parameters,
          catalogIsKnown: !connection.monitor.catalog.models.isEmpty)
        workspace.setPluginTabs(plugins.activeTabs)
      }
  }
}
