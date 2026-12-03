import CoreGraphics
import Foundation
import HubKit
import Testing

@testable import HubCore

@MainActor
struct GenerationSessionFloatTests {
  let job = GenerationJob(prompt: "p", model: "a.ckpt", parameters: GenerationParameters(steps: 4, seed: 9, randomSeed: false))

  private func floatImage() -> CGImage {
    let pixels: [Float] = [0.5, 0.5, 0.5, 1]
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue
      | CGBitmapInfo.byteOrder32Little.rawValue)
    return CGImage(
      width: 1, height: 1, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: 16,
      space: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, bitmapInfo: info,
      provider: CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData)!,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
  }

  private func maker() -> FloatImageMaker {
    let image = floatImage()
    return { image }
  }

  @Test func resultsKnowTheirTwin() async throws {
    let results = try await run([.floatImages([maker()]), .finished([testImage()])])
    let result = try #require(results.first)
    #expect(result.hasFloatTwin)
    let url = try #require(result.fileURL)
    #expect(GeneratedImage.fromFile(url, date: Date(), maxPixel: 64)?.hasFloatTwin == true)
  }

  @Test func leftoverTwinTakesTheName() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = PNGImageStore(folder: folder)
    let date = Date()
    let first = try store.save(testImage(), job: job, index: 0, date: date, elapsed: nil)
    try FloatTIFF.write(floatImage(), besides: first)
    try FileManager.default.removeItem(at: first)  // as in the Finder: the twin stays
    let second = try store.save(testImage(), job: job, index: 0, date: date, elapsed: nil)
    #expect(second != first)
    #expect(!FloatTIFF.exists(besides: second))
  }

  /// Runs the batches with the scripted updates and returns the results, oldest first.
  private func run(_ updates: [GenerationUpdate], batches: Int = 1, prepare: (URL) throws -> Void = { _ in }) async throws
    -> [GeneratedImage]
  {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try prepare(folder)
    let backend = FakeBackend(.success(ModelCatalog(models: [CatalogModel(file: "a.ckpt", name: "A", family: "flux2_9b")], loras: [], fileCount: 1)))
    await backend.setGeneration(updates)
    let monitor = ConnectionMonitor()
    await monitor.replaceBackend(backend)
    let session = GenerationSession(store: PNGImageStore(folder: folder))
    session.start(Array(repeating: job, count: batches), backend: backend, monitor: monitor)
    #expect(await eventually { !session.isRunning })
    return session.results.reversed()
  }

  private func hasTwin(_ result: GeneratedImage) -> Bool {
    result.fileURL.map { FloatTIFF.exists(besides: $0) } ?? false
  }

  @Test func writesTwinPerImage() async throws {
    let results = try await run([.floatImages([maker(), nil]), .finished([testImage(), testImage()])])
    let ordered = results.sorted { ($0.fileURL?.lastPathComponent.count ?? 0) < ($1.fileURL?.lastPathComponent.count ?? 0) }
    #expect(ordered.map(hasTwin) == [true, false])
  }

  /// A store whose "PNG" is in a folder that does not exist: the twin cannot be written.
  private struct NowhereStore: ImageStore {
    func save(_ image: CGImage, job: GenerationJob, index: Int, date: Date, elapsed: TimeInterval?) throws -> URL {
      URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/a.png")
    }
  }

  @Test func twinFailureKeepsThePicture() async throws {
    let backend = FakeBackend(.success(ModelCatalog(models: [CatalogModel(file: "a.ckpt", name: "A", family: "flux2_9b")], loras: [], fileCount: 1)))
    await backend.setGeneration([.floatImages([maker()]), .finished([testImage()])])
    let monitor = ConnectionMonitor()
    await monitor.replaceBackend(backend)
    let session = GenerationSession(store: NowhereStore())
    session.start(job, backend: backend, monitor: monitor)
    #expect(await eventually { !session.isRunning })
    #expect(session.results.first?.fileURL != nil)
    #expect(session.results.first?.saveError == nil)
  }

  @Test func floatsAreUsedOnce() async throws {
    let results = try await run([.floatImages([maker()]), .finished([testImage()]), .finished([testImage()])])
    #expect(results.count == 2)
    #expect(results.filter(hasTwin).count == 1)
  }
}
