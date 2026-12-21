import AppKit

/// Opens the app that runs the language models' server (Preferences › LLM › «App Server»), hidden and without taking
/// the front from DT Hub. An app already running is left as it is.
@MainActor
enum ServerAppLauncher {
  static func open(_ url: URL) async -> Bool {
    let path = url.standardizedFileURL.path
    if NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL?.standardizedFileURL.path == path }) {
      return true
    }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.hides = true
    configuration.addsToRecentItems = false
    return (try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)) != nil
  }
}
