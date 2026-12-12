import AppKit
import DTHubPluginKit
import SwiftUI

@MainActor
final class RefocusPlugin: DTHubPlugin {
  /// Any family, any model: Refocus does not generate, it blurs a picture by its depth.
  let manifest = DTHubManifest(
    id: "com.exiztenz.dthub.refocus", name: "Refocus", version: "1.1.1", symbol: "camera.aperture", families: nil,
    requiresEditModel: false, tools: RFTools.declarations)
  let state: RFState
  private var host: DTHubHost?

  init() {
    let models = RFModelStore()
    // The Metal renderer is made when the first blur is asked for, and kept.
    let renderer = RFLazyRenderer()
    // MoGe-3: opening the model to check it would load 660 MB, so the check is that its files are there.
    let mogeModels = RFModelStore(
      files: RFModelManifest.moge3, packageName: RFModelManifest.moge3PackageName, baseURL: RFModelManifest.moge3BaseURL,
      validate: { RFMoGeEstimator.looksCompiled($0) })
    state = RFState(
      models: models,
      estimate: { image in try await RFDepthEstimator(modelURL: models.compiledURL).estimate(image) },
      render: { image, levels, radii, optics in try renderer.get().render(image, levels: levels, radii: radii, optics: optics) },
      mogeModels: mogeModels,
      estimateMoGe: { image in try await RFMoGeEstimator(modelURL: mogeModels.compiledURL).estimate(image) })
    // The choice of depth model is kept for the next time, in the plug-in's own defaults.
    let defaults = UserDefaults(suiteName: "com.exiztenz.dthub.refocus") ?? .standard
    state.onDepthSourceChange = { defaults.set($0.rawValue, forKey: "depthSource") }
    struct Kept: Codable {
      var depth: [String: RFCurve]
      var blur: RFCurve
    }
    if let data = defaults.data(forKey: "curves"), let kept = try? JSONDecoder().decode(Kept.self, from: data) {
      var depth: [RFDepthSource: RFCurve] = [:]
      for (name, curve) in kept.depth { if let source = RFDepthSource(rawValue: name) { depth[source] = curve } }
      state.restore(depthCurves: depth, blurCurve: kept.blur)
    }
    if let data = defaults.data(forKey: "lens"), let lens = try? JSONDecoder().decode(RFLens.self, from: data) {
      state.restore(depthCurves: [:], blurCurve: nil, lens: lens)
    }
    state.onLensChange = { defaults.set(try? JSONEncoder().encode($0), forKey: "lens") }
    state.onCurvesChange = { depth, blur in
      let kept = Kept(depth: Dictionary(uniqueKeysWithValues: depth.map { ($0.key.rawValue, $0.value) }), blur: blur)
      defaults.set(try? JSONEncoder().encode(kept), forKey: "curves")
    }
    if let saved = defaults.string(forKey: "depthSource"), let source = RFDepthSource(rawValue: saved) {
      state.setDepthSource(source)
    }
  }

  func makeViewController() -> NSViewController {
    let actions = RFViewActions(
      saveToResults: { [weak self] in self?.saveToResults() },
      saveToDesktop: { [weak self] in
        guard let self else { return }
        Task { await self.state.saveToDesktop() }
      },
      chooseSource: { [weak self] in self?.state.setDepthSource($0) },
      downloadModel: { [weak self] in
        guard let self else { return }
        Task { await self.state.downloadModel() }
      })
    return NSHostingController(rootView: RFView(state: state, actions: actions))
  }

  func start(host: DTHubHost) {
    self.host = host
    Task { await state.prepare() }
  }

  func handle(_ message: Data) async -> Data? {
    switch DTHubMessage.type(of: message) {
    case "context":
      state.apply(context: message)
      return nil
    case "activate":
      state.active = true
      return nil
    case "deactivate":
      state.active = false
      return nil
    case "project":
      return nil
    case "tool.call":
      guard let call = DTHubToolCall(message), let host else { return DTHubMessage.bare("unsupported") }
      return await RFTools.handle(call, state: state, connection: RFTools.Connection(contribute: { await host.contribute($0) }))
    default:
      return DTHubMessage.bare("unsupported")
    }
  }

  private func saveToResults() {
    guard let host else { return }
    Task { await state.saveToResults { await host.contribute($0) } }
  }
}

/// The renderer, made on first use (a Mac without Metal finds out when it is asked for a blur, not at start).
final class RFLazyRenderer: @unchecked Sendable {
  private let lock = NSLock()
  private var renderer: RFRenderer?

  func get() throws -> RFRenderer {
    try lock.withLock {
      if let renderer { return renderer }
      let made = try RFRenderer()
      renderer = made
      return made
    }
  }
}

@objc(RefocusEntry)
public final class RefocusEntry: DTHubPluginEntry {
  public override func makePlugin() -> any DTHubPlugin { RefocusPlugin() }
}
