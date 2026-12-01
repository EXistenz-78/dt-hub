import AppKit
import DTHubDesign
import HubCore
import SwiftUI

/// The folders button of the Explore tab: a panel with one row per source (the projects, then the extra folders), each
/// with an eye that shows or hides its pictures. The button is lit while something is hidden.
struct ExploreFoldersButton: View {
  @Bindable var model: GalleryModel

  @State private var isOpen = false

  /// With more folders than this the list scrolls.
  private static let rowsBeforeScrolling = 9
  private static let listHeight: CGFloat = 360

  var body: some View {
    Button("results.explore.folders") { isOpen.toggle() }
      .buttonStyle(DSPillButtonStyle(prominent: model.hidesSomething))
      .fixedSize()
      .popover(isPresented: $isOpen, arrowEdge: .bottom) { panel }
  }

  private var panel: some View {
    Group {
      if model.extraFolders.count > Self.rowsBeforeScrolling {
        ScrollView { rows }.frame(height: Self.listHeight)
      } else {
        rows
      }
    }
    .frame(width: 320)
  }

  private var rows: some View {
    VStack(alignment: .leading, spacing: 2) {
      row(.projects, name: Text("results.explore.projects"), path: model.outputFolder.path)
      Divider().padding(.vertical, 4)
      if model.extraFolders.isEmpty {
        Text("results.explore.noFolders").foregroundStyle(.secondary).padding(.vertical, 4)
      }
      ForEach(model.extraFolders, id: \.self) { folder in
        row(.folder(folder), name: Text(verbatim: folder.lastPathComponent), path: folder.path) {
          DSIconButton(String(localized: "results.explore.removeFolder"), systemImage: "trash", tint: DS.remove) {
            Task { await model.removeFolder(folder) }
          }
        }
      }
    }
    .padding(DS.boxPadding)
  }

  private func row<Trailing: View>(
    _ source: GallerySource, name: Text, path: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }
  ) -> some View {
    let isShown = model.isVisible(source)
    return HStack(spacing: DS.controlGap) {
      DSIconButton(
        String(localized: "results.explore.showHide"), systemImage: isShown ? "eye" : "eye.slash",
        tint: isShown ? Color.primary : Color.secondary
      ) {
        // ⌥-click acts on the others too: only this source, or all but this one.
        if NSEvent.modifierFlags.contains(.option) { model.solo(source) } else { model.toggle(source) }
      }
      .accessibilityValue(name)
      name
        .lineLimit(1)
        .truncationMode(.middle)
        .foregroundStyle(isShown ? Color.primary : Color.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(path)
      trailing()
    }
  }
}
