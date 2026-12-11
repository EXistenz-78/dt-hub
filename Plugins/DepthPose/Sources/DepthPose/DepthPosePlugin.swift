import AppKit
import DTHubPluginKit
import SwiftUI

@MainActor
final class DepthPosePlugin: DTHubPlugin {
  /// Any family, but only with a model that takes pictures as references (an edit or in-context model): for the
  /// others the Moodboard maps are of no use, so DT Hub switches the plug-in off and hides its tab.
  let manifest = DTHubManifest(
    id: "com.exiztenz.dthub.depthpose", name: "Depth & Pose", version: "1.3.1", symbol: "figure.stand", families: nil,
    requiresEditModel: true, tools: DPTools.declarations)
  private let state = DPState(
    store: DPStore(), models: DPModelStore(validate: { CoreMLMoGeModel.looksCompiled($0) }), detector: VisionPoseDetector(),
    makeDepth: { url in DepthEstimator(model: try CoreMLDepthModel(compiledModel: url)) },
    poseModels: DPModelStore(
      files: DPModelManifest.dwposeLF16, packageName: DPModelManifest.dwposeLPackageName,
      baseURL: DPModelManifest.dwposeLBaseURL),
    makeFullPose: { url in
      DWPoseDetector(network: try CoreMLPoseNetwork(compiledModel: url), boxFinder: VisionPersonBoxFinder(), sweeps: true)
    },
    mogeModels: DPModelStore(
      files: DPModelManifest.moge3ViTLF16, packageName: DPModelManifest.moge3PackageName,
      baseURL: DPModelManifest.moge3BaseURL,
      // The default check opens the model, on every unit: too heavy for this one, and the Neural Engine must not get it.
      validate: { CoreMLMoGeModel.looksCompiled($0) }),
    makeMoGe: { url in MoGeEstimator(model: CoreMLMoGeModel(compiledModel: url)) })
  private var host: DTHubHost?

  func makeViewController() -> NSViewController {
    let actions = DPViewActions(
      create: { [weak self] in
        guard let self else { return }
        Task { await self.state.create() }
      },
      send: { [weak self] in self?.send() },
      saveToDesktop: { [weak self] in self?.state.saveToDesktop() },
      download: { [weak self] kind in
        guard let self else { return }
        Task { await self.state.downloadModel(kind) }
      },
      cancel: { [weak self] kind in self?.state.cancelDownload(kind) })
    return NSHostingController(rootView: DPView(state: state, actions: actions))
  }

  func start(host: DTHubHost) {
    self.host = host
    // Before the models are looked for. A move on the same disk, so nothing to wait for.
    DPModelStore.adoptModels()
    Task { await state.prepare() }
  }

  func handle(_ message: Data) async -> Data? {
    switch DTHubMessage.type(of: message) {
    case "context":
      state.apply(context: message)
      return nil
    case "project":
      // The choice of maps belongs to the open project.
      if let project = try? JSONDecoder().decode(DTHubProject.self, from: message) {
        state.switchProject(folder: URL(fileURLWithPath: project.folder, isDirectory: true), adoptLegacy: project.adoptLegacy)
      }
      return nil
    case "activate":
      state.active = true
      Task { await state.noticeNewModels() }
      return nil
    case "deactivate":
      state.active = false
      return nil
    case "tool.call":
      guard let call = DTHubToolCall(message), let host else { return DTHubMessage.bare("unsupported") }
      return await DPTools.handle(call, state: state, connection: DPTools.Connection(contribute: { await host.contribute($0) }))
    default:
      return DTHubMessage.bare("unsupported")
    }
  }

  private func send() {
    guard let host else { return }
    Task { await state.send { await host.contribute($0) } }
  }
}

@objc(DepthPoseEntry)
public final class DepthPoseEntry: DTHubPluginEntry {
  public override func makePlugin() -> any DTHubPlugin { DepthPosePlugin() }
}
