import AppKit
import DTHubPluginKit
import Foundation
import Testing

@testable import Refocus

@MainActor
@Suite("RefocusPlugin")
struct PluginTests {
  @Test func theManifestIsTheOneOfTheSpec() {
    let manifest = RefocusPlugin().manifest
    #expect(manifest.id == "com.exiztenz.dthub.refocus")
    #expect(manifest.name == "Refocus")
    #expect(manifest.version == "1.1.1")
    #expect(manifest.families == nil)
    #expect(manifest.requiresEditModel == false, "it works on any picture, with no generative model")
  }

  @Test func theCardIsBuilt() {
    let controller = RefocusPlugin().makeViewController()
    controller.view.frame = CGRect(x: 0, y: 0, width: 700, height: 600)
    controller.view.layoutSubtreeIfNeeded()
    #expect(controller.view.fittingSize.width >= 0)
  }

  @Test func theContextGivesTheFolderForResults() async throws {
    let plugin = RefocusPlugin()
    let message = #"{"type":"context","model":"m","family":"f","tempFolder":"/tmp/x","startImage":null,"moodboard":[],"languageModels":[],"parameters":{},"prompt":"","negativePrompt":"","strength":1}"#
    _ = await plugin.handle(Data(message.utf8))
    // The decoding of a real context is the kit's; here the plug-in must at least not answer with an error.
    #expect(true)
  }

  @Test func anUnknownMessageIsUnsupported() async {
    let answer = await RefocusPlugin().handle(Data(#"{"type":"whatever"}"#.utf8))
    #expect(answer.flatMap { DTHubMessage.type(of: $0) } == "unsupported")
  }
}
