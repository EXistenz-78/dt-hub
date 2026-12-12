import AppKit
import DTHubDesign
import SwiftUI
import UniformTypeIdentifiers

/// What the buttons do; the plug-in fills it, a test leaves it empty.
struct RFViewActions {
  var saveToResults: () -> Void = {}
  var saveToDesktop: () -> Void = {}
  var chooseSource: (RFDepthSource) -> Void = { _ in }
  var downloadModel: () -> Void = {}
  static var none: RFViewActions { RFViewActions() }
}

/// The card, in two modes: *Depth map* shows the map with its curve, *Refocus* the picture with the blur curve. The picture
/// is on top and the curve editor below. A picture is dropped on it or chosen from a file; in Refocus a click on it moves
/// the focus.
struct RFView: View {
  var state: RFState
  let actions: RFViewActions
  @State private var dropTargeted = false

  var body: some View {
    VStack(spacing: 0) {
      DSPanelHeader(icon: "camera.aperture", title: L.text(.title))
      VStack(alignment: .leading, spacing: DS.rowGap) {
        modePicker
        if state.mode == .depthMap { sourcePicker }
        stage
        if state.original != nil {
          if state.mode == .depthMap { depthControls } else { refocusControls }
        }
        modelSection
        if let notice = state.notice {
          Text(notice).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(DS.panelPadding)
    }
    .dsPanel()
    .padding(DS.groupGap)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
  }

  // MARK: The two modes

  private var modePicker: some View {
    Picker(
      L.text(.curve), selection: Binding(get: { state.mode }, set: { state.setMode($0) })
    ) {
      Text(L.text(.depthMapMode)).tag(RFMode.depthMap)
      Text(L.text(.refocusMode)).tag(RFMode.refocus)
    }
    .pickerStyle(.segmented)
    .labelsHidden()
  }

  // MARK: The depth model

  private var sourcePicker: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(L.text(.depthModel)).font(.caption).foregroundStyle(.secondary)
      Picker(
        L.text(.depthModel),
        selection: Binding(get: { state.depthSource }, set: { actions.chooseSource($0) })
      ) {
        Text(verbatim: "Depth Anything").tag(RFDepthSource.depthAnything)
        Text(verbatim: "MoGe-3").tag(RFDepthSource.moge)
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      if state.depthSource == .moge {
        Text(L.text(.mogeLicence)).font(.caption2).foregroundStyle(.secondary)
      }
    }
  }

  // MARK: The picture

  private var stage: some View {
    ZStack {
      RoundedRectangle(cornerRadius: DS.minorRadius, style: .continuous)
        .fill(Color.primary.opacity(dropTargeted ? 0.14 : 0.06))
      RoundedRectangle(cornerRadius: DS.minorRadius, style: .continuous)
        .strokeBorder(DS.accent.opacity(dropTargeted ? 0.9 : 0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
      if let shown = state.mode == .depthMap ? (state.depthImage ?? state.working) : (state.preview ?? state.working) {
        GeometryReader { geometry in
          let size = CGSize(width: shown.width, height: shown.height)
          ZStack {
            Image(nsImage: NSImage(cgImage: shown, size: .zero)).resizable().interpolation(.high).scaledToFit()
              .frame(width: geometry.size.width, height: geometry.size.height)
            let marker = RFFocusMapper.point(fraction: state.focus, in: geometry.size, imageSize: size)
            if state.mode == .refocus {
              Circle().strokeBorder(.white, lineWidth: 2).background(Circle().stroke(.black.opacity(0.5), lineWidth: 4))
                .frame(width: 26, height: 26).position(marker).allowsHitTesting(false)
            }
            if state.isWorking {
              ProgressView().controlSize(.small).padding(8).background(.ultraThinMaterial, in: Capsule())
            }
          }
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0).onChanged { value in
              if state.mode == .refocus,
                let fraction = RFFocusMapper.fraction(point: value.location, in: geometry.size, imageSize: size) {
                state.setFocus(x: fraction.x, y: fraction.y)
              }
            })
        }
        .padding(6)
      } else {
        VStack(spacing: 8) {
          Image(systemName: "photo.badge.plus").font(.system(size: 28)).foregroundStyle(.secondary)
          Text(L.text(.dropHere)).font(.callout).foregroundStyle(.secondary)
          Button(L.text(.choose), action: chooseFile).buttonStyle(DSPillButtonStyle())
        }
      }
    }
    .frame(minHeight: 260, maxHeight: .infinity)
    .accessibilityElement(children: .contain)
    .onDrop(of: [.image, .fileURL, .url], isTargeted: $dropTargeted, perform: drop)
  }

  private var depthControls: some View {
    VStack(alignment: .leading, spacing: 4) {
      curveHeader(.depthCurveHint, reset: { state.resetDepthCurve() })
      RFCurveView(
        curve: state.depthCurve, visible: 0...1, shift: 0, histogram: state.histogram, marker: nil,
        change: { state.setDepthCurve($0) })
    }
  }

  private var refocusControls: some View {
    VStack(alignment: .leading, spacing: DS.rowGap) {
      VStack(alignment: .leading, spacing: 4) {
        curveHeader(.blurCurveHint, reset: { state.resetBlurCurve() })
        RFCurveView(
          curve: state.blurCurve, visible: 0...Float(RFBlurPlan.levelCount - 1), shift: Float(state.focusLevel ?? 0),
          histogram: [], marker: state.focusLevel.map(Float.init), change: { state.setBlurCurve($0) })
      }
      HStack(spacing: DS.controlGap) {
        Button(action: actions.saveToResults) {
          HStack(spacing: DS.pillIconGap) {
            Image(systemName: "square.and.arrow.down.on.square")
            Text(L.text(.saveToResults))
          }
        }
        .buttonStyle(DSPillButtonStyle(prominent: true))
        .disabled(state.preview == nil || state.isSaving)
        Button(action: actions.saveToDesktop) {
          HStack(spacing: DS.pillIconGap) {
            Image(systemName: "desktopcomputer")
            Text(L.text(.saveToDesktop))
          }
        }
        .buttonStyle(DSPillButtonStyle())
        .disabled(state.preview == nil || state.isSaving)
        Button(L.text(.choose), action: chooseFile).buttonStyle(DSPillButtonStyle())
      }
    }
  }

  private func curveHeader(_ hint: L.Key, reset: @escaping () -> Void) -> some View {
    HStack(alignment: .top, spacing: DS.controlGap) {
      Text(L.text(hint)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      Button(L.text(.resetCurve), action: reset).buttonStyle(DSPillButtonStyle())
    }
  }

  /// The model: a button when it is not there, a bar while it comes.
  @ViewBuilder private var modelSection: some View {
    switch state.modelState {
    case .downloading(let value):
      VStack(alignment: .leading, spacing: 6) {
        ProgressView(value: value).tint(DS.accent)
        Text(L.format(.downloading, Int((value * 100).rounded()))).font(.caption).foregroundStyle(.secondary)
      }
    case .missing, .damaged:
      VStack(alignment: .leading, spacing: 6) {
        Text(L.text(state.modelState == .damaged ? .modelDamaged : .modelMissing)).font(.caption).foregroundStyle(.secondary)
        Button(action: actions.downloadModel) {
          HStack(spacing: DS.pillIconGap) {
            Image(systemName: "arrow.down.circle")
            Text(L.text(state.depthSource == .moge ? .downloadMoGe : .downloadModel))
          }
        }
        .buttonStyle(DSPillButtonStyle())
      }
    case .ready:
      EmptyView()
    }
  }

  // MARK: Getting a picture

  private func chooseFile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url { state.setImage(file: url) }
  }

  /// Takes the picture of what was dropped: its data when the source hands it over, the file otherwise. An address alone
  /// is not followed (the plug-in only contacts GitHub, and only for the model).
  private func drop(_ providers: [NSItemProvider]) -> Bool {
    guard let provider = providers.first else { return false }
    let state = state
    let name = provider.suggestedName ?? ""
    if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
      _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
        Task { @MainActor in
          if let data { state.setImage(data: data, name: name) } else { state.dropHadNoPicture() }
        }
      }
    } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      _ = provider.loadObject(ofClass: URL.self) { url, _ in
        Task { @MainActor in
          if let url, url.isFileURL { state.setImage(file: url) } else { state.dropHadNoPicture() }
        }
      }
    } else {
      state.dropHadNoPicture()
    }
    return true
  }
}
