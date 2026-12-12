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
    #expect(manifest.version == "1.0")
    #expect(manifest.families == nil)
    #expect(manifest.requiresEditModel == false, "it works on any picture, with no generative model")
  }

  @Test func theCardIsBuilt() {
    #expect(RefocusPlugin().makeViewController().view.frame.width >= 0)
  }

  @Test func anUnknownMessageIsUnsupported() async {
    let answer = await RefocusPlugin().handle(Data(#"{"type":"whatever"}"#.utf8))
    #expect(answer.flatMap { DTHubMessage.type(of: $0) } == "unsupported")
  }
}
