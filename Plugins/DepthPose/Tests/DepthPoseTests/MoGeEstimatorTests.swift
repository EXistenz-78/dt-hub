import CoreGraphics
import Foundation
import Testing

@testable import DepthPose

/// A geometry model that records what it was asked: the normals are the picture it was given, the points a flat wall
/// facing the camera (or whatever `makePoints` says), the mask 1 everywhere.
final class FakeGeometryModel: DPGeometryModel, @unchecked Sendable {
  private let lock = NSLock()
  private var _received: [(Int, Int)] = []
  var received: [(Int, Int)] { lock.withLock { _received } }
  var failure: (any Error)?
  var gate: DispatchSemaphore?
  var makePoints: (@Sendable (Int, Int) -> [Float])?

  func inputSize(forWidth width: Int, height: Int) -> (width: Int, height: Int) {
    let shape = CoreMLMoGeModel.shape(width: width, height: height)
    return (shape.width, shape.height)
  }

  func predict(_ image: CGImage) throws -> DPGeometry {
    lock.withLock { _received.append((image.width, image.height)) }
    gate?.wait()
    if let failure { throw failure }
    let count = image.width * image.height
    var points = [Float](repeating: 0, count: count * 3)
    for i in (count * 2)..<(count * 3) { points[i] = 2 }
    return DPGeometry(
      normal: image, width: image.width, height: image.height,
      points: makePoints?(image.width, image.height) ?? points, mask: [Float](repeating: 1, count: count))
  }
}

@Suite("MoGeEstimator")
struct MoGeEstimatorTests {
  @Test func theShapeFollowsTheProportions() {
    func name(_ w: Int, _ h: Int) -> String { CoreMLMoGeModel.shape(width: w, height: h).name }
    #expect(name(1600, 900) == "landscape")
    #expect(name(900, 1600) == "portrait")
    #expect(name(1000, 1000) == "square")
    #expect(name(1100, 1000) == "square")
    #expect(name(1160, 1000) == "landscape")
    #expect(name(860, 1000) == "portrait")
    let land = CoreMLMoGeModel.shape(width: 1600, height: 900)
    #expect(land.width == 896 && land.height == 672)
    let port = CoreMLMoGeModel.shape(width: 900, height: 1600)
    #expect(port.width == 672 && port.height == 896)
    let square = CoreMLMoGeModel.shape(width: 5, height: 5)
    #expect(square.width == 784 && square.height == 784)
  }

  @Test func theNormalMapHasThePicturesSizeAndColours() throws {
    let model = FakeGeometryModel()
    let maps = try MoGeEstimator(model: model).maps(for: Pictures.image(width: 80, height: 60), normal: true, depth: false)
    let normal = try #require(maps.normal)
    #expect(normal.width == 80 && normal.height == 60)
    #expect(normal.colorSpace?.numberOfComponents == 3)
    #expect(maps.depth == nil)
    #expect(model.received.count == 1)
  }

  @Test func aBigPictureIsReduced() throws {
    let model = FakeGeometryModel()
    let maps = try MoGeEstimator(model: model).maps(for: Pictures.image(width: 3000, height: 600), normal: true, depth: false)
    #expect(maps.normal?.width == 2048 && maps.normal?.height == 410)
    #expect(model.received.first! == (896, 672))
  }

  @Test func thePaddingIsCutAway() throws {
    // A very wide picture leaves black bands above and below inside the model input.
    let maps = try MoGeEstimator(model: FakeGeometryModel()).maps(
      for: Pictures.image(width: 400, height: 100, red: 200), normal: true, depth: false)
    let normal = try #require(maps.normal)
    for (x, y) in [(0, 0), (399, 0), (0, 99), (399, 99)] {
      #expect(abs(Pictures.pixel(normal, x, y)[0] - 200) <= 3, "corner \(x),\(y)")
    }
  }

  @Test func aFailingModelThrows() {
    let model = FakeGeometryModel()
    model.failure = Boom()
    #expect(throws: Boom.self) {
      try MoGeEstimator(model: model).maps(for: Pictures.image(width: 40, height: 40), normal: true, depth: false)
    }
  }

  @Test func theDepthMapIsAtThePicturesSizeAndFromTheSameRun() throws {
    let model = FakeGeometryModel()
    model.makePoints = { TiltedPlane.points(width: $0, height: $1) }
    let maps = try MoGeEstimator(model: model).maps(for: Pictures.image(width: 400, height: 100), normal: true, depth: true)
    let depth = try #require(maps.depth)
    #expect(depth.width == 400 && depth.height == 100)
    #expect(depth.colorSpace?.numberOfComponents == 1)
    #expect(Pictures.pixel(depth, 200, 99)[0] > Pictures.pixel(depth, 200, 0)[0])
    #expect(maps.normal != nil && model.received.count == 1)
    let alone = try MoGeEstimator(model: model).maps(for: Pictures.image(width: 80, height: 60), normal: false, depth: true)
    #expect(alone.normal == nil && alone.depth != nil)
  }

  @Test func theCheckOfAnInstalledModelOnlyLooksAtItsFiles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("moge-check-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root.appendingPathComponent("weights"), withIntermediateDirectories: true)
    for name in ["coremldata.bin", "model.mil"] { try Data("x".utf8).write(to: root.appendingPathComponent(name)) }
    #expect(!CoreMLMoGeModel.looksCompiled(root), "no weights")
    try Data("x".utf8).write(to: root.appendingPathComponent("weights/weight.bin"))
    #expect(CoreMLMoGeModel.looksCompiled(root))
  }

  @Test func aModelThatDoesNotOpenSaysSo() {
    let model = CoreMLMoGeModel(compiledModel: URL(fileURLWithPath: "/nonexistent.mlmodelc"))
    #expect(throws: DPMoGeError.cannotLoad) { try model.predict(Pictures.image(width: 784, height: 784)) }
  }
}
