import DTHubDesign
import HubCore
import SwiftUI

/// The panel at the left of the main window: the queue, or the snippets.
struct LeftDrawer: View {
  enum Mode: String {
    case queue, snippets
  }

  let queueStore: QueueStore
  let queueRunner: QueueRunner
  let generation: GenerationController
  let snippets: SnippetStore
  let draft: SnippetDraft
  @AppStorage("drawer.mode") private var mode = Mode.queue

  var body: some View {
    VStack(alignment: .leading, spacing: DS.controlGap) {
      Picker(selection: $mode) {
        Text(String(localized: "drawer.mode.queue")).tag(Mode.queue)
        Text(String(localized: "drawer.mode.snippets")).tag(Mode.snippets)
      } label: {
        EmptyView()
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      switch mode {
      case .queue: QueueSidebar(store: queueStore, runner: queueRunner, generation: generation)
      case .snippets: SnippetPanel(store: snippets, draft: draft)
      }
    }
    .padding(DS.panelPadding)
    .frame(width: QueueSidebar.width)
    .frame(maxHeight: .infinity, alignment: .top)
    .dsPanel()
  }
}
