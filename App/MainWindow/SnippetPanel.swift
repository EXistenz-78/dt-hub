import AppKit
import DTHubDesign
import HubCore
import HubKit
import SwiftUI
import UniformTypeIdentifiers

/// What is being written in the two fields; kept while the drawer shows the queue or is closed.
@MainActor
@Observable
final class SnippetDraft {
  var name = ""
  var text = ""
  /// The snippet being edited; nil for a new one.
  var editing: UUID?

  func edit(_ snippet: Snippet) {
    name = snippet.name
    text = snippet.text
    editing = snippet.id
  }

  func clear() {
    name = ""
    text = ""
    editing = nil
  }
}

/// The snippets: name and content to add one, then the list by group. A click shows the content; a drag drops the text
/// in any text field of the app, or moves the snippet to a group.
struct SnippetPanel: View {
  let store: SnippetStore
  @Bindable var draft: SnippetDraft

  /// The group being named: a new one, or one being renamed.
  private enum Naming: Equatable {
    case new
    case rename(UUID)
  }

  /// The snippet whose content is shown.
  @State private var shown: UUID?
  @State private var deleting: Snippet?
  @State private var deletingGroup: SnippetGroup?
  @State private var naming: Naming?
  @State private var groupName = ""

  /// Goes with the text of a dragged snippet, for the groups: only this app reads it.
  private static let dragType = UTType(exportedAs: "com.dthub.snippet-id")

  var body: some View {
    VStack(alignment: .leading, spacing: DS.controlGap) {
      form
      Divider()
      list
      Button(String(localized: "snippet.newGroup")) {
        groupName = ""
        naming = .new
      }
      .frame(maxWidth: .infinity)
    }
    .alert(
      naming == .new ? String(localized: "snippet.newGroup") : String(localized: "snippet.group.rename"),
      isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })
    ) {
      TextField(String(localized: "snippet.groupName"), text: $groupName)
      Button(String(localized: "snippet.ok")) { commitGroupName() }
      Button(String(localized: "snippet.cancel"), role: .cancel) {}
    }
    .confirmationDialog(
      String(format: String(localized: "snippet.delete.confirm"), deleting?.name ?? ""),
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting
    ) { snippet in
      Button(String(localized: "snippet.delete"), role: .destructive) {
        if draft.editing == snippet.id { draft.clear() }
        store.delete(id: snippet.id)
      }
    }
    .confirmationDialog(
      String(format: String(localized: "snippet.group.delete.confirm"), deletingGroup?.name ?? ""),
      isPresented: Binding(get: { deletingGroup != nil }, set: { if !$0 { deletingGroup = nil } }),
      presenting: deletingGroup
    ) { group in
      Button(String(localized: "snippet.group.delete"), role: .destructive) { store.deleteGroup(id: group.id) }
    }
  }

  // MARK: The two fields

  private var form: some View {
    VStack(alignment: .leading, spacing: 8) {
      TextField(String(localized: "snippet.name"), text: $draft.name)
        .textFieldStyle(.roundedBorder)
        .onSubmit(save)
      TextEditor(text: $draft.text)
        .font(.body)
        .scrollContentBackground(.hidden)
        .padding(6)
        .frame(height: 96)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .topLeading) {
          if draft.text.isEmpty {
            Text(String(localized: "snippet.content"))
              .foregroundStyle(.tertiary)
              .padding(.horizontal, 11)
              .padding(.vertical, 6)
              .allowsHitTesting(false)
          }
        }
        .accessibilityLabel(String(localized: "snippet.content"))
      HStack {
        if draft.editing != nil {
          Button(String(localized: "snippet.cancel")) { draft.clear() }
        }
        Spacer(minLength: 0)
        Button(String(localized: "snippet.save"), action: save)
          .buttonStyle(DSPillButtonStyle(prominent: true))
          .disabled(!canSave)
      }
    }
  }

  private var canSave: Bool {
    !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func save() {
    if store.save(name: draft.name, text: draft.text, editing: draft.editing) { draft.clear() }
  }

  private func commitGroupName() {
    switch naming {
    case .new: store.addGroup(name: groupName)
    case .rename(let id): store.renameGroup(id: id, to: groupName)
    case nil: break
    }
  }

  // MARK: The list

  private var list: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 2) {
        ForEach(store.groups) { group in
          groupSection(group)
        }
        let loose = store.snippets(in: nil)
        ForEach(loose) { row($0) }
        if loose.isEmpty && store.groups.isEmpty {
          Text(String(localized: "snippet.empty"))
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 20)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(maxHeight: .infinity)
    // Dropped outside every group, a snippet leaves its group.
    .contentShape(Rectangle())
    .onDrop(of: [Self.dragType], isTargeted: nil) { drop($0, into: nil) }
  }

  private func groupSection(_ group: SnippetGroup) -> some View {
    SnippetGroupSection(
      group: group, dropType: Self.dragType,
      toggle: { store.setCollapsed(!group.isCollapsed, group: group.id) },
      rename: {
        groupName = group.name
        naming = .rename(group.id)
      },
      delete: { deletingGroup = group },
      drop: { drop($0, into: group.id) }
    ) {
      let members = store.snippets(in: group.id)
      if members.isEmpty {
        Text(String(localized: "snippet.group.empty")).font(.caption).foregroundStyle(.tertiary).padding(.vertical, 3)
      }
      ForEach(members) { row($0) }
    }
  }

  private func row(_ snippet: Snippet) -> some View {
    Text(verbatim: snippet.name)
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.vertical, 4)
      .padding(.horizontal, 6)
      .contentShape(Rectangle())
      .onTapGesture { shown = snippet.id }
      .onDrag {
        Self.provider(for: snippet)
      } preview: {
        Text(verbatim: snippet.name).padding(8).background(.regularMaterial)
      }
      .contextMenu {
        Button(String(localized: "snippet.copy")) { copy(snippet) }
        Button(String(localized: "snippet.edit")) { draft.edit(snippet) }
        Button(String(localized: "snippet.delete"), role: .destructive) { deleting = snippet }
      }
      .popover(
        isPresented: Binding(get: { shown == snippet.id }, set: { if !$0, shown == snippet.id { shown = nil } }),
        arrowEdge: .trailing
      ) {
        content(of: snippet)
      }
      .accessibilityAddTraits(.isButton)
  }

  private func content(of snippet: Snippet) -> some View {
    VStack(alignment: .leading, spacing: DS.controlGap) {
      Text(verbatim: snippet.name).font(.headline)
      ScrollView {
        Text(verbatim: snippet.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      }
      .frame(maxHeight: 260)
      .fixedSize(horizontal: false, vertical: snippet.text.count < 400)
      HStack {
        Button(String(localized: "snippet.delete"), role: .destructive) {
          shown = nil
          deleting = snippet
        }
        Spacer()
        Button(String(localized: "snippet.copy")) { copy(snippet) }
        Button(String(localized: "snippet.edit")) {
          shown = nil
          draft.edit(snippet)
        }
      }
    }
    .padding(14)
    .frame(width: 320)
  }

  private func copy(_ snippet: Snippet) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(snippet.text, forType: .string)
  }

  // MARK: Dragging

  /// The text, which every text field takes, and the id.
  private static func provider(for snippet: Snippet) -> NSItemProvider {
    let provider = NSItemProvider(object: snippet.text as NSString)
    let id = Data(snippet.id.uuidString.utf8)
    provider.registerDataRepresentation(forTypeIdentifier: dragType.identifier, visibility: .ownProcess) { done in
      done(id, nil)
      return nil
    }
    return provider
  }

  private func drop(_ providers: [NSItemProvider], into group: UUID?) -> Bool {
    let type = Self.dragType.identifier
    guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(type) }) else { return false }
    let store = store
    _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
      guard let data, let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else { return }
      Task { @MainActor in store.move(id: id, to: group) }
    }
    return true
  }
}

/// A group's header, which closes and opens it, and its snippets; a snippet dropped anywhere on it joins it.
private struct SnippetGroupSection<Content: View>: View {
  let group: SnippetGroup
  let dropType: UTType
  let toggle: () -> Void
  let rename: () -> Void
  let delete: () -> Void
  let drop: ([NSItemProvider]) -> Bool
  @ViewBuilder let content: Content
  @State private var targeted = false

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 6) {
        Button(action: toggle) {
          HStack(spacing: 6) {
            Image(systemName: group.isCollapsed ? "chevron.right" : "chevron.down")
              .font(.system(size: 10, weight: .semibold))
              .frame(width: 12)
            Text(verbatim: group.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 0)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        Menu {
          actions
        } label: {
          Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(String(localized: "snippet.group.menu"))
      }
      .padding(.vertical, 4)
      .contextMenu { actions }
      if !group.isCollapsed {
        VStack(alignment: .leading, spacing: 2) { content }.padding(.leading, 18)
      }
    }
    .background(
      RoundedRectangle(cornerRadius: 6, style: .continuous).fill(targeted ? DS.accent.opacity(0.25) : Color.clear)
    )
    .contentShape(Rectangle())
    .onDrop(of: [dropType], isTargeted: $targeted, perform: drop)
  }

  @ViewBuilder private var actions: some View {
    Button(String(localized: "snippet.group.rename"), action: rename)
    Button(String(localized: "snippet.group.delete"), role: .destructive, action: delete)
  }
}
