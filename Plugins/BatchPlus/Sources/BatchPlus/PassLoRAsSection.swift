import DTHubDesign
import DTHubPluginKit
import SwiftUI

/// The LoRAs each pass adds to those of the tab: a row per pass with a button that opens the searchable list, and a
/// line per chosen LoRA with its weight and the trash. A choice the model cannot take stays, greyed, and is not sent.
struct PassLoRAsSection: View {
  @ObservedObject var state: BatchPlusState

  /// Nil until the user opens or closes it: then it is open with few passes, or with something chosen.
  @State private var opened: Bool?
  /// The pass (from 1) whose list is open.
  @State private var adding: Int?
  @State private var search = ""

  private static let passesOpenAtFirst = 6

  private var isOpen: Binding<Bool> {
    Binding(
      get: { opened ?? (state.session.count <= Self.passesOpenAtFirst || state.session.passLoras.contains { !$0.isEmpty }) },
      set: { opened = $0 })
  }

  var body: some View {
    DisclosureGroup(isExpanded: isOpen) {
      VStack(alignment: .leading, spacing: DS.controlGap) {
        ForEach(1...state.session.samplerLimit, id: \.self) { pass in
          passRows(pass)
        }
      }
      .padding(.top, 4)
    } label: {
      Text(L.text(.passLoRAs))
    }
  }

  private func chosen(_ pass: Int) -> [PassLoRA] {
    state.session.passLoras.indices.contains(pass - 1) ? state.session.passLoras[pass - 1] : []
  }

  private func name(_ file: String) -> String {
    state.loraCatalog?.first { $0.file == file }?.name ?? (file as NSString).deletingPathExtension
  }

  private func passRows(_ pass: Int) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: DS.controlGap) {
        Text(L.format(.pass, pass)).font(.callout)
        Spacer(minLength: DS.controlGap)
        DSIconButton(L.text(.addLoRA), systemImage: "plus") {
          search = ""
          adding = pass
        }
        .popover(
          isPresented: Binding(get: { adding == pass }, set: { if !$0, adding == pass { adding = nil } }),
          arrowEdge: .bottom
        ) { picker(pass) }
      }
      ForEach(chosen(pass), id: \.file) { lora in
        chosenRow(lora, pass: pass)
      }
    }
  }

  private func chosenRow(_ lora: PassLoRA, pass: Int) -> some View {
    let available = state.isAvailable(lora.file)
    return HStack(spacing: DS.controlGap) {
      Text(verbatim: name(lora.file) + (available ? "" : " (\(L.text(.loraUnavailable)))"))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(lora.file)
      Spacer(minLength: DS.controlGap)
      WeightField(weight: lora.weight) { state.typeWeight($0, of: lora.file, pass: pass) }
        .disabled(!available)
      DSIconButton(L.text(.removeLoRA), systemImage: "trash", tint: DS.remove) {
        state.session.remove(file: lora.file, fromPass: pass)
      }
    }
    .padding(.leading, DS.panelPadding)
  }

  private func picker(_ pass: Int) -> some View {
    let wanted = search.trimmingCharacters(in: .whitespaces)
    let listed = state.availableLoRAs.filter {
      wanted.isEmpty || $0.name.localizedStandardContains(wanted) || ($0.category ?? "").localizedStandardContains(wanted)
    }
    let taken = Set(chosen(pass).map(\.file))
    return VStack(alignment: .leading, spacing: DS.controlGap) {
      TextField(L.text(.searchLoRA), text: $search).textFieldStyle(.roundedBorder)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          if listed.isEmpty {
            Text(L.text(.noLoRA)).foregroundStyle(.secondary)
          }
          ForEach(listed, id: \.file) { lora in
            Button {
              state.addLoRA(lora.file, toPass: pass)
            } label: {
              HStack(spacing: 8) {
                Image(systemName: taken.contains(lora.file) ? "checkmark" : "plus").frame(width: 14)
                Text(verbatim: lora.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                if let category = lora.category { Text(verbatim: category).font(.caption).foregroundStyle(.secondary) }
              }
              .padding(.vertical, 2)
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(taken.contains(lora.file))
            .opacity(taken.contains(lora.file) ? 0.5 : 1)
          }
        }
      }
    }
    .padding(10)
    .frame(width: 340, height: 360)
  }
}

/// The weight of a chosen LoRA. It writes at every key; the text is put right (within the limits) on Return and when
/// the field is left.
private struct WeightField: View {
  let weight: Double
  let type: (String) -> Void

  @State private var text = ""
  @FocusState private var focused: Bool

  var body: some View {
    TextField(L.text(.loraWeight), text: $text)
      .textFieldStyle(.roundedBorder)
      .multilineTextAlignment(.trailing)
      .frame(width: 64)
      .focused($focused)
      .onAppear { text = BatchPlusState.weightText(weight) }
      .onChange(of: text) { if focused { type(text) } }
      .onSubmit { text = BatchPlusState.weightText(weight) }
      .onChange(of: focused) { if !focused { text = BatchPlusState.weightText(weight) } }
      // A change from outside (an agent) shows, unless the user is typing.
      .onChange(of: weight) { if !focused { text = BatchPlusState.weightText(weight) } }
  }
}
