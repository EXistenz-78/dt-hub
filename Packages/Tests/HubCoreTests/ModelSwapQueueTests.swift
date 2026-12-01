import Foundation
import HubKit
import Testing

@testable import HubCore

/// The choice of files a queue entry keeps, and what the Results sidebar says of it.
struct ModelSwapQueueTests {
  private func entry(_ swap: ModelSwap?) -> QueueEntry {
    QueueEntry(preset: Preset(name: "", model: "m.ckpt", prompt: "p", negativePrompt: "", parameters: .default), modelSwap: swap)
  }

  @Test func anEntryKeepsTheFilesChosenWhenItWasAdded() throws {
    for swap in [ModelSwap(textEncoder: "a.ckpt"), ModelSwap()] {
      let read = try JSONDecoder().decode(QueueEntry.self, from: JSONEncoder().encode(entry(swap)))
      #expect(read.modelSwap == swap, "no files chosen is a choice too")
    }
    let old = try JSONDecoder().decode(QueueEntry.self, from: Data(#"{"preset":{"name":"","model":"m.ckpt"}}"#.utf8))
    #expect(old.modelSwap == nil)
  }

  @Test func aKeptChoiceUsesOnlyTheFilesStillThere() {
    let kept = ModelSwap(textEncoder: "a.ckpt", autoencoder: "gone.ckpt").limited(to: ["a.ckpt"])
    #expect(kept.swap == ModelSwap(textEncoder: "a.ckpt") && kept.missing == [.vae: "gone.ckpt"])
    let none = ModelSwap().limited(to: [])
    #expect(none.swap == nil && none.missing.isEmpty)
  }

  @Test func theResultSaysWhichOtherFilesMadeIt() {
    func rows(_ swap: ModelSwap?) -> [ResultInfo.Row] {
      let job = GenerationJob(prompt: "p", model: "m.ckpt", parameters: .default, modelSwap: swap)
      let image = GeneratedImage(image: testImage(), job: job, date: .now, fileURL: nil, saveError: nil)
      return ResultInfo(image).sections.first { $0.kind == .model }?.rows ?? []
    }
    #expect(!rows(nil).contains { $0.field == .textEncoder || $0.field == .vae })
    let both = rows(ModelSwap(textEncoder: "a.ckpt", autoencoder: "b.ckpt"))
    #expect(both.first { $0.field == .textEncoder }?.value == "a.ckpt")
    #expect(both.first { $0.field == .vae }?.value == "b.ckpt")
  }
}
