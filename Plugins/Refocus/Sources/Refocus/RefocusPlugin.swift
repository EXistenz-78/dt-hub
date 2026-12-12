import AppKit
import DTHubPluginKit
import SwiftUI

@MainActor
final class RefocusPlugin: DTHubPlugin {
  /// Any family, any model: Refocus does not generate, it blurs a picture by its depth.
  let manifest = DTHubManifest(
    id: "com.exiztenz.dthub.refocus", name: "Refocus", version: "1.0", symbol: "camera.aperture", families: nil,
    requiresEditModel: false, tools: RFTools.declarations)
  private var host: DTHubHost?

  func makeViewController() -> NSViewController {
    NSHostingController(rootView: Text(L.text(.title)))
  }

  func start(host: DTHubHost) {
    self.host = host
  }

  func handle(_ message: Data) async -> Data? {
    switch DTHubMessage.type(of: message) {
    case "context", "project", "activate", "deactivate":
      return nil
    default:
      return DTHubMessage.bare("unsupported")
    }
  }
}

@objc(RefocusEntry)
public final class RefocusEntry: DTHubPluginEntry {
  public override func makePlugin() -> any DTHubPlugin { RefocusPlugin() }
}
