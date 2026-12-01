import AppKit
import DTHubDesign
import DTHubPluginKit
import SwiftUI
import UniformTypeIdentifiers

/// "Your LoRAs": every LoRA of the server, by family, with its thumbnail and notes, and the two jobs that fill them in.
struct LAListCard: View {
  @ObservedObject var state: LAState
  var body: some View {
    VStack(spacing: 0) {
      DSPanelHeader(icon: "square.stack.3d.up", title: state.text(.listTitle))
      rows.padding(DS.panelPadding)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .dsPanel()
  }

  private var rows: some View {
    VStack(alignment: .leading, spacing: DS.rowGap) {
      HStack(spacing: DS.controlGap) {
        Spacer(minLength: 0)
        Toggle(isOn: $state.onlyIncomplete) { Image(systemName: "photo.badge.exclamationmark") }
          .toggleStyle(.button)
          .controlSize(.small)
          .help(state.text(.filterIncomplete))
          .accessibilityLabel(state.text(.filterIncomplete))
        TextField(state.text(.filterPlaceholder), text: $state.filter)
          .textFieldStyle(.roundedBorder)
          .frame(maxWidth: 240)
      }
      jobsRow
      LACategoryFilter(state: state)
      if let message = state.jobs.message {
        Text(verbatim: message).font(.caption).foregroundStyle(DS.remove)
      }
      if state.store.isUnreadable {
        Text(verbatim: state.text(.unreadableStore)).font(.caption).foregroundStyle(DS.remove)
      }
      if let blocker = state.blocker {
        Text(verbatim: text(of: blocker))
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      } else {
        list
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func text(of blocker: LAState.Blocker) -> String {
    switch blocker {
    case .notActive: state.text(.notActive)
    case .oldApp: state.text(.needsNewApp)
    case .noLoRAs: state.text(.noLoRAs)
    }
  }

  /// "Find pages" and "Summarise all", each with how many LoRAs it has to do; while one runs, its progress and "Stop".
  @ViewBuilder private var jobsRow: some View {
    let toSearch = state.jobs.toSearch(in: state.catalog).count
    let toSummarise = state.jobs.toSummarise(in: state.catalog).count
    HStack(spacing: DS.controlGap) {
      if state.jobs.running != nil {
        ProgressView().controlSize(.small)
        if let progress = state.jobs.progress {
          Text(verbatim: L.text(.progress, progress.done, progress.total)).font(.caption).monospacedDigit()
        }
        Button(state.text(.stop)) { state.jobs.stop() }
          .buttonStyle(DSPillButtonStyle())
      } else {
        Button {
          state.flushNotes()
          Task { await state.jobs.searchAll(state.catalog) }
        } label: {
          countLabel("safari", toSearch)
        }
        .buttonStyle(DSPillButtonStyle())
        .disabled(toSearch == 0 || state.isBusy)
        .help(L.text(.findPages, toSearch))
        .accessibilityLabel(L.text(.findPages, toSearch))
        Button {
          state.flushNotes()
          Task { await state.jobs.summariseAll(state.catalog) }
        } label: {
          countLabel("text.line.2.summary", toSummarise)
        }
        .buttonStyle(DSPillButtonStyle())
        .disabled(toSummarise == 0 || state.isBusy || !state.hasLanguageModel)
        .help(state.hasLanguageModel ? L.text(.summariseAll, toSummarise) : state.text(.needsLLM))
        .accessibilityLabel(L.text(.summariseAll, toSummarise))
        Text(verbatim: state.text(.jobsNote)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 0)
      // In this row and not a row of its own: one more child of the column made SwiftUI's size negotiation explode.
      LATriggerReview(state: state)
    }
  }

  private func countLabel(_ symbol: String, _ count: Int) -> some View {
    HStack(spacing: DS.pillIconGap) {
      Image(systemName: symbol)
      Text(verbatim: "\(count)").monospacedDigit()
    }
  }

  /// Coming back to the tab (the app rebuilds its view, and a scroll view starts from the top), the LoRA last selected is put at
  /// the top of the list. Only that one is remembered, not where the list was: a lazy list does not know the height of the
  /// rows it has not made, so an offset is unreliable, and a plain list draws every row and slows the whole app.
  private var list: some View {
    ScrollViewReader { proxy in
      scrollContent
        .task {
          guard let file = state.lastSelectedFile else { return }
          // The rows lay out after the view appears.
          try? await Task.sleep(for: .milliseconds(60))
          proxy.scrollTo(file, anchor: .top)
        }
    }
  }

  private var scrollContent: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 4) {
        ForEach(state.groups, id: \.family) { group in
          let isOpen = state.isOpen(group)
          Button { withAnimation(.easeInOut(duration: 0.15)) { state.toggle(group) } } label: {
            HStack(spacing: 4) {
              Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                .font(.caption2.weight(.semibold))
                .frame(width: 10)
                .accessibilityHidden(true)
              Text(verbatim: title(of: group)).font(.caption.weight(.semibold))
              Text(verbatim: "· \(group.loras.count)").font(.caption).monospacedDigit()
              Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .disabled(state.isSearching)
          .padding(.top, DS.controlGap)
          .accessibilityLabel(title(of: group))
          if isOpen {
            ForEach(group.loras, id: \.file) { lora in
              LARow(state: state, lora: lora)
                .id(lora.file)
            }
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .topLeading)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func title(of group: LAState.Group) -> String {
    let name = group.family ?? state.text(.unknownFamily)
    return group.isCurrent ? name + " · " + state.text(.currentModel) : name
  }
}

/// One LoRA: closed, its thumbnail, name, trigger word, weight and the first line of its notes; open, the notes to
/// write and the link of its page (its thumbnail, with the menu, is on the preview card). "Add" is on both.
struct LARow: View {
  @ObservedObject var state: LAState
  let lora: DTHubCatalogLoRA
  @State private var link = ""
  @State private var confirming = false
  @State private var dropTargeted = false

  private var file: String { lora.file }
  private var isOpen: Bool { state.openFile == file }
  private var entry: LAEntry { state.entry(for: file) }

  var body: some View {
    HStack(alignment: .top, spacing: DS.rowGap) {
      LAThumbnailView(url: state.thumbnailURL(for: file), side: 64)
      VStack(alignment: .leading, spacing: 3) {
        HStack(alignment: .firstTextBaseline, spacing: DS.controlGap) {
          Text(verbatim: lora.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
          if let category = state.category(of: file) {
            Text(verbatim: state.name(of: category)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
          }
          Image(systemName: isOpen ? "chevron.up" : "chevron.down")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
          Spacer(minLength: 0)
          browserControl
          addControl
        }
        // The name closes an open row; anywhere on a closed row opens it.
        .contentShape(Rectangle())
        .onTapGesture { if isOpen { state.openFile = nil } else { open() } }
        meta
        if isOpen { opened } else { preview }
      }
    }
    .padding(8)
    .background(RoundedRectangle(cornerRadius: DS.boxRadius).fill(isOpen ? AnyShapeStyle(.background.opacity(0.35)) : AnyShapeStyle(.clear)))
    .overlay(
      RoundedRectangle(cornerRadius: DS.boxRadius)
        .strokeBorder(dropTargeted ? AnyShapeStyle(DS.accent) : isOpen ? AnyShapeStyle(.separator) : AnyShapeStyle(.clear), lineWidth: dropTargeted ? 2 : 1)
    )
    // A picture dropped on the row is its thumbnail: a file from the Finder, or a picture dragged from a browser.
    .onDrop(of: [.image, .fileURL, .url], isTargeted: $dropTargeted, perform: drop)
    .contentShape(Rectangle())
    .onTapGesture { if !isOpen { open() } }
    // The field shows the link the entry has: a search, or "Not this one", changes it under an open row.
    .onAppear { link = entry.link ?? "" }
    .onChange(of: entry.link) { _, new in link = new ?? "" }
    .confirmationDialog(state.text(.replaceNotesQuestion), isPresented: $confirming) {
      Button(state.text(.replace)) { state.startImport(for: file, link: link, notes: .replace) }
      Button(state.text(.keepMine)) { state.startImport(for: file, link: link, notes: .keepUsers) }
      Button(state.text(.cancel), role: .cancel) {}
    }
  }

  private func open() {
    link = entry.link ?? ""
    state.openFile = file
  }

  /// "trigger: … · weight …", then where the LoRA's page stands.
  private var meta: some View {
    HStack(spacing: 6) {
      Text(
        verbatim: (lora.trigger.isEmpty ? state.text(.noTrigger) : L.text(.trigger, lora.trigger)) + " · "
          + L.text(.weight, Self.format(lora.weight))
      )
      .font(.caption)
      .foregroundStyle(.secondary)
      .lineLimit(1)
      .truncationMode(.middle)
      if state.jobs.isRaw(file) {
        LATag(text: state.text(.toSummarise), warning: true)
      } else if entry.foundBySearch {
        LATag(text: state.text(.foundAuto))
      } else if entry.searched && entry.link == nil {
        if entry.candidates.isEmpty {
          LATag(text: state.text(.pageNotFound), warning: true)
        } else {
          LATag(text: state.text(.choosePage))
        }
      }
    }
  }

  private var preview: some View {
    let first = LAText.firstLine(state.notes(for: file))
    return Text(verbatim: first.isEmpty ? state.text(.noNotes) : first)
      .foregroundStyle(.secondary)
      .lineLimit(1)
      .truncationMode(.tail)
  }

  /// The compass: opens the LoRA's page in the browser, when it has one.
  @ViewBuilder private var browserControl: some View {
    if let url = entry.link.flatMap({ URL(string: $0) }), LAHosts.isAllowed(url) {
      Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "safari") }
        .buttonStyle(.plain)
        .help(state.text(.openInBrowser))
        .accessibilityLabel(state.text(.openInBrowser))
    }
  }

  /// "Add", or "already in the list" for a LoRA that is on the Generation tab.
  @ViewBuilder private var addControl: some View {
    HStack(spacing: DS.controlGap) {
      let onTab = state.isOnTab(file)
      let canReplace = !onTab || state.hasOtherLoRAsOnTab(than: file)
      if onTab { LATag(text: state.text(.onTab)) }
      if !onTab || canReplace {
        DSButtonPill {
          if !onTab {
            DSIconButton(
              state.text(.add), systemImage: "plus.square.on.square",
              help: state.canAdd(lora) ? nil : state.text(.otherFamily)
            ) { Task { await state.add(lora) } }
              .disabled(!state.canAdd(lora) || !state.active)
          }
          if canReplace {
            DSIconButton(
              state.text(.replace), systemImage: "arrow.uturn.right.square",
              help: state.canAdd(lora) ? state.text(.replaceHelp) : state.text(.otherFamily)
            ) { Task { await state.replace(with: lora) } }
              .disabled(!state.canAdd(lora) || !state.active)
          }
        }
      }
    }
  }

  @ViewBuilder private var opened: some View {
    TextEditor(text: Binding(get: { state.notes(for: file) }, set: { state.setNotes($0, for: file) }))
      .font(.body)
      .scrollContentBackground(.hidden)
      .padding(4)
      .frame(height: 96)
      .background(RoundedRectangle(cornerRadius: 8).fill(.background.opacity(0.5)))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
      .accessibilityLabel(state.text(.notes))
    HStack(spacing: DS.controlGap) {
      TextField(state.text(.link), text: $link)
        .textFieldStyle(.roundedBorder)
      if state.importing == file {
        ProgressView().controlSize(.small)
        Button(state.text(.cancel)) { state.cancelImport() }
          .buttonStyle(DSPillButtonStyle())
      } else {
        DSIconButton(state.text(.importPage), systemImage: "square.and.arrow.down.fill") {
          if state.needsConfirmationToImport(file) { confirming = true } else { state.startImport(for: file, link: link, notes: .keepUsers) }
        }
        .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.isBusy)
      }
      if state.jobs.isRaw(file) {
        DSIconButton(
          state.text(.summarise), systemImage: "text.line.2.summary",
          help: state.hasLanguageModel ? nil : state.text(.needsLLM)
        ) { Task { await state.summarise(lora) } }
          .disabled(state.isBusy || !state.hasLanguageModel)
      }
    }
    if !entry.candidates.isEmpty { candidates }
    HStack(spacing: DS.controlGap) {
      if entry.foundBySearch {
        Button(state.text(.notThisOne)) { state.notThisOne(file) }
        .buttonStyle(DSPillButtonStyle())
        .disabled(state.isBusy)
      }
      if entry.searched && entry.link == nil {
        Button(state.text(.searchAgain)) {
          Task { await state.jobs.searchAgain(lora) }
        }
        .buttonStyle(DSPillButtonStyle())
        .disabled(state.isBusy)
      }
    }
    if let message = state.rowMessage(for: file) {
      Text(verbatim: message).font(.caption).foregroundStyle(DS.remove)
    }
  }

  /// The pages the search found without one of the LoRA's own name: the user looks at them and takes one, or none.
  private var candidates: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(entry.candidates, id: \.link) { candidate in
        HStack(spacing: DS.controlGap) {
          VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: candidate.title).lineLimit(1).truncationMode(.middle)
            Text(verbatim: detail(of: candidate)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
          Button {
            if let url = URL(string: candidate.link), LAHosts.isAllowed(url) { NSWorkspace.shared.open(url) }
          } label: {
            Image(systemName: "safari")
          }
          .buttonStyle(.plain)
          .help(state.text(.openInBrowser))
          .accessibilityLabel(state.text(.openInBrowser))
          Button(state.text(.useThis)) {
            link = candidate.link
            if state.needsConfirmationToImport(file) { confirming = true } else { state.startImport(for: file, link: candidate.link, notes: .keepUsers) }
          }
          .buttonStyle(DSPillButtonStyle())
          .disabled(state.isBusy)
        }
      }
    }
    .padding(8)
    .background(RoundedRectangle(cornerRadius: 8).fill(.background.opacity(0.35)))
  }

  /// "Civitai · Krea 2", or "Hugging Face · 40,308 downloads".
  private func detail(of candidate: LACandidate) -> String {
    var parts = [candidate.link.contains("huggingface.co") ? "Hugging Face" : "Civitai"]
    if let info = candidate.info { parts.append(info) }
    if let downloads = candidate.downloads { parts.append(L.text(.downloads, downloads)) }
    return parts.joined(separator: " · ")
  }

  /// Takes the picture of what was dropped: its data when the source hands it over, the file otherwise. An address
  /// alone is not followed (the plug-in only contacts Civitai and Hugging Face, and only for pages).
  private func drop(_ providers: [NSItemProvider]) -> Bool {
    guard let provider = providers.first else { return false }
    let state = state
    let file = file
    if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
      _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
        Task { @MainActor in
          if let data { state.setThumbnail(fromData: data, for: file) } else { state.dropHadNoPicture(for: file) }
        }
      }
    } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      _ = provider.loadObject(ofClass: URL.self) { url, _ in
        Task { @MainActor in
          if let url, url.isFileURL { state.setThumbnail(fromFile: url, for: file) } else { state.dropHadNoPicture(for: file) }
        }
      }
    } else {
      state.dropHadNoPicture(for: file)
    }
    return true
  }

  static func format(_ weight: Double) -> String {
    weight.formatted(.number.precision(.fractionLength(0...2)))
  }
}
