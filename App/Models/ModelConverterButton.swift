import AppKit
import DTHubDesign
import HubCore
import SwiftUI

/// Opens Model Converter, or its page on GitHub when it is not in the Applications folder.
struct ModelConverterButton: View {
  @State private var app = ModelConverterApp.installed()

  var body: some View {
    Button {
      // Looked for again: it may have been installed or removed since the tab appeared.
      app = ModelConverterApp.installed()
      if let app {
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
      } else {
        NSWorkspace.shared.open(ModelConverterApp.downloadPage)
      }
    } label: {
      Label(
        app == nil ? "models.converter.get" : "models.converter.open",
        systemImage: app == nil ? "arrow.down.circle" : "arrow.triangle.2.circlepath")
    }
    .buttonStyle(DSPillButtonStyle())
    .onAppear { app = ModelConverterApp.installed() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      app = ModelConverterApp.installed()
    }
  }
}
