import AppKit
import DTHubPluginKit
import SwiftUI

@MainActor
final class RefocusPlugin: DTHubPlugin {
  /// Any family, any model: Refocus does not generate, it blurs a picture by its depth.
  let manifest = DTHubManifest(
    id: "com.exiztenz.dthub.refocus", name: "Refocus", version: "1.0", symbol: "camera.aperture", families: nil,
    requiresEditModel: false, tools: RFTools.declarations)
  let state: RFState
  private var host: DTHubHost?

  init() {
    let models = RFModelStore()
    // The Metal renderer is made when the first blur is asked for, and kept.
    let renderer = RFLazyRenderer()
    state = RFState(
      models: models,
      estimate: { image in try await RFDepthEstimator(modelURL: models.compiledURL).estimate(image) },
      render: { image, coc, radius in try renderer.get().render(image, coc: coc, maxRadius: radius) })
  }

  func makeViewController() -> NSViewController {
    let actions = RFViewActions(
      saveToResults: { [weak self] in self?.saveToResults() },
      saveToDesktop: { [weak self] in
        guard let self else { return }
        Task { await self.state.saveToDesktop() }
      },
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
