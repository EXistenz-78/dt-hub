import CoreGraphics
import Foundation
import Testing

@testable import Refocus

@Suite("RFMoGe")
struct RFMoGeTests {
  /// Planes x, y, z of a `width`×`height` point map: a wall whose distance is `z(x, y)`, seen by a pinhole camera.
  private func points(_ width: Int, _ height: Int, z: (Int, Int) -> Float) -> [Float] {
    var out = [Float](repeating: 0, count: 3 * width * height)
    for y in 0..<height {
      for x in 0..<width {
        let i = y * width + x
        let depth = z(x, y)
        let u = (Float(x) / Float(width - 1) - 0.5)
        let v = (Float(y) / Float(height - 1) - 0.5)
        out[i] = u * depth
        out[width * height + i] = v * depth
        out[2 * width * height + i] = depth
      }
    }
    return out
  }

  @Test func whatIsFartherIsLessNear() {
    let w = 40, h = 30
    let p = points(w, h) { x, _ in 2 + Float(x) * 0.1 }  // farther to the right
    let near = RFMoGeDepth.nearness(points: p, mask: [Float](repeating: 1, count: w * h), width: w, height: h)
    #expect(near.count == w * h && near.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
    #expect(near[15 * w + 2] > near[15 * w + 37])
    #expect(near[15 * w + 2] > 0.8 && near[15 * w + 37] < 0.1, "stretched over the whole range")
  }

  @Test func whatTheModelDoesNotVouchForIsFar() {
    let w = 40, h = 30
    let p = points(w, h) { x, _ in 2 + Float(x) * 0.1 }
    var mask = [Float](repeating: 1, count: w * h)
    for y in 0..<10 { for x in 0..<40 { mask[y * w + x] = 0 } }  // a sky on top
    let near = RFMoGeDepth.nearness(points: p, mask: mask, width: w, height: h)
    #expect(near[3 * w + 5] == 0 && near[9 * w + 30] == 0)
    #expect(near[20 * w + 5] > 0.5)
  }

  @Test func aSceneAtOneDistanceIsMidAndNeverNaN() {
    let w = 24, h = 16
    let p = points(w, h) { _, _ in 3 }
    let near = RFMoGeDepth.nearness(points: p, mask: [Float](repeating: 1, count: w * h), width: w, height: h)
    #expect(near.allSatisfy { $0.isFinite && abs($0 - 0.5) < 1e-4 })
  }

  @Test func noValidPixelGivesAFlatZeroMap() {
    let w = 10, h = 10
    let p = points(w, h) { _, _ in 2 }
    let near = RFMoGeDepth.nearness(points: p, mask: [Float](repeating: 0, count: w * h), width: w, height: h)
    #expect(near.allSatisfy { $0 == 0 })
  }

  @Test func theInputShapeFollowsTheProportions() {
    #expect(RFMoGeEstimator.shape(forWidth: 1600, height: 1000) == RFDepthShape(name: "landscape", width: 966, height: 728))
    #expect(RFMoGeEstimator.shape(forWidth: 1000, height: 1600) == RFDepthShape(name: "portrait", width: 728, height: 966))
    #expect(RFMoGeEstimator.shape(forWidth: 1000, height: 1000) == RFDepthShape(name: "square", width: 840, height: 840))
  }

  @Test func thePictureIsFittedInsideWithoutDeformation() {
    let place = RFMoGeEstimator.fit(width: 1600, height: 1600, into: RFDepthShape(name: "landscape", width: 966, height: 728))
    #expect(place.width == 728 && place.height == 728 && place.x == 119 && place.y == 0)
  }

  /// With the real model (about 670 MB; skipped when it is not on this Mac): the map has the picture's size.
  @Test func theRealModelGivesAMapAtThePictureSize() async throws {
    let store = RFModelStore(
      files: RFModelManifest.moge3, packageName: RFModelManifest.moge3PackageName, baseURL: RFModelManifest.moge3BaseURL)
    guard FileManager.default.fileExists(atPath: store.compiledURL.appendingPathComponent("coremldata.bin").path) else { return }
    let (image, _) = RFTestImage.make(width: 300, height: 200) { x, y in (UInt8(x % 256), UInt8(y % 256), 120) }
    let map = try await RFMoGeEstimator(modelURL: store.compiledURL).estimate(image)
    #expect(map.width == 300 && map.height == 200 && map.near.count == 60_000)
    #expect(map.near.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
  }
}

@Suite("RFDepthMapStretch")
struct RFDepthMapStretchTests {
  @Test func theLogStretchKeepsTheEndsAndOrderAndOpensTheFarEnd() {
    let map = RFDepthMap(width: 6, height: 1, near: [0, 0.003, 0.015, 0.1, 0.7, 1])
    let out = map.logStretched(strength: 30)
    #expect(out.near.first == 0 && abs(out.near.last! - 1) < 1e-6)
    #expect(zip(out.near, out.near.dropFirst()).allSatisfy { $0 < $1 }, "order kept")
    #expect(out.near[2] > 0.10 && out.near[3] > 0.35, "the squeezed far end is opened up: \(out.near)")
    #expect(out.near.allSatisfy { $0 >= 0 && $0 <= 1 })
  }

  @Test func aZeroStrengthChangesNothing() {
    let map = RFDepthMap(width: 3, height: 1, near: [0, 0.2, 1])
    #expect(map.logStretched(strength: 0).near == map.near)
  }

  @Test func depthAnythingIsStretchedAndMoGeIsNot() async throws {
    #expect(RFDepthSource.depthAnything.logStrength > 0)
    #expect(RFDepthSource.moge.logStrength == 0)
  }
}
