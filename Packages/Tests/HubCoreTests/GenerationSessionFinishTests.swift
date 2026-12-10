import CoreGraphics
import Foundation
import HubKit
import Testing

@testable import HubCore

@MainActor
struct GenerationSessionFinishTests {
  let catalog = ModelCatalog(
    models: [CatalogModel(file: "a.ckpt", name: "A", family: "flux2_9b")], loras: [], fileCount: 1)
  let job = GenerationJob(prompt: "p", model: "a.ckpt", parameters: GenerationParameters(steps: 4, seed: 9, randomSeed: false))

  func connected(_ backend: FakeBackend) async -> ConnectionMonitor {
    let monitor = ConnectionMonitor()
    await monitor.replaceBackend(backend)
    return monitor
  }

  @Test func theFinishedPictureIsWhatIsSavedAndShown() async throws {
    let backend = FakeBackend(.success(catalog))
    await backend.setGeneration([.finished([testImage(width: 32, height: 16)])])
    let monitor = await connected(backend)
    let store = MemoryImageStore()
    let session = GenerationSession(store: store)
    let finished = snapbackPicture(8, 8) { _, _ in (1, 2, 3) }
    session.start([job], backend: backend, monitor: monitor, finish: { _ in finished })
    await session.waitUntilFinished()
    #expect(store.count == 1)
    #expect(session.results.first?.image.width == 8)
  }

  @Test func anIntermediatePictureIsLeftAlone() async throws {
    let backend = FakeBackend(.success(catalog))
    await backend.setGeneration([.finished([testImage(width: 32, height: 16)])])
    let monitor = await connected(backend)
    let session = GenerationSession(store: MemoryImageStore())
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("finish-\(UUID()).png")
    defer { try? FileManager.default.removeItem(at: url) }
    let finished = snapbackPicture(8, 8) { _, _ in (1, 2, 3) }
    session.start([job], backend: backend, monitor: monitor, intermediate: url, finish: { _ in finished })
    await session.waitUntilFinished()
    #expect(session.intermediateResult?.width == 32)
  }
}
