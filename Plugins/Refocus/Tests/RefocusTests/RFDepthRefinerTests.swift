import Foundation
import Testing

@testable import Refocus

@Suite("RFDepthRefiner")
struct RFDepthRefinerTests {
  private func map(_ width: Int, _ height: Int, _ f: (Int, Int) -> Float) -> RFDepthMap {
    var near = [Float](repeating: 0, count: width * height)
    for y in 0..<height { for x in 0..<width { near[y * width + x] = f(x, y) } }
    return RFDepthMap(width: width, height: height, near: near)
  }

  private func guide(_ width: Int, _ height: Int, _ f: (Int, Int) -> Float) -> [Float] {
    (0..<(width * height)).map { f($0 % width, $0 / width) }
  }

  @Test func aFlatDepthStaysFlat() {
    let depth = map(40, 30) { _, _ in 0.4 }
    let g = guide(40, 30) { x, y -> Float in
      let v = (x * 7 + y * 3) % 10
      return Float(v) / 10
    }
    let out = RFDepthRefiner.refine(depth, guide: g, radius: 4, epsilon: 1e-3)
    #expect(out.near.allSatisfy { abs($0 - 0.4) < 1e-4 })
  }

  @Test func aSoftDepthEdgeSnapsToTheEdgeOfThePicture() {
    // The picture has a hard edge at x = 20; the depth has the same step, but smeared over x 14…26 (as an
    // up-scaled map is).
    let g = guide(60, 12) { x, _ in x < 20 ? 0.1 : 0.9 }
    let depth = map(60, 12) { x, _ in min(max(Float(x - 14) / 12, 0), 1) }
    let out = RFDepthRefiner.refine(depth, guide: g, radius: 6, epsilon: 1e-3)
    let before = depth.near[6 * 60 + 21] - depth.near[6 * 60 + 19]
    let after = out.near[6 * 60 + 21] - out.near[6 * 60 + 19]
    #expect(after > 3 * before, "the step across the picture's edge was \\(before), now \\(after)")
    #expect(after > 0.3)
  }

  @Test func aThinDarkLineGetsItsOwnDepth() {
    // A one-pixel dark line (a hair) in front (near 1) of a bright wall (near 0); the depth map is blurry and smears
    // the line into the wall.
    let g = guide(60, 12) { x, _ in x == 30 ? 0.05 : 0.9 }
    let depth = map(60, 12) { x, _ -> Float in
      let distance = Float(abs(x - 30))
      return max(0, 1 - distance / 4) * 0.5
    }
    let out = RFDepthRefiner.refine(depth, guide: g, radius: 4, epsilon: 1e-4)
    let row = 6 * 60
    let before = depth.near[row + 30] - depth.near[row + 32]
    let after = out.near[row + 30] - out.near[row + 32]
    #expect(after > before + 0.05, "the line stands out more from the wall beside it: \(before) → \(after)")
    #expect(out.near[row + 33] <= depth.near[row + 33] + 1e-3, "and the wall beside it is not pulled forward")
  }

  @Test func theResultStaysInsideTheRangeOfTheMap() {
    let g = guide(50, 40) { x, y -> Float in
      let v = (x * 13 + y * 29) % 17
      return Float(v) / 17
    }
    let depth = map(50, 40) { x, y -> Float in
      let parity = Float((x / 5 + y / 5) % 2)
      return parity * 0.6 + 0.2
    }
    let out = RFDepthRefiner.refine(depth, guide: g, radius: 5, epsilon: 1e-3)
    #expect(out.near.allSatisfy { $0.isFinite && $0 >= 0.2 - 1e-5 && $0 <= 0.8 + 1e-5 })
  }

  @Test func aGuideWithNoStructureJustSmooths() {
    let g = [Float](repeating: 0.5, count: 30 * 30)
    let depth = map(30, 30) { x, _ in x < 15 ? 0 : 1 }
    let out = RFDepthRefiner.refine(depth, guide: g, radius: 3, epsilon: 1e-3)
    #expect(out.near.allSatisfy { $0.isFinite })
    #expect(out.near[15 * 30 + 15] > 0.2 && out.near[15 * 30 + 15] < 0.8)
  }

  @Test func aWrongSizedGuideOrASillyRadiusReturnsTheMapAsItIs() {
    let depth = map(10, 10) { x, _ in Float(x) / 9 }
    #expect(RFDepthRefiner.refine(depth, guide: [0.5], radius: 3, epsilon: 1e-3).near == depth.near)
    let g = [Float](repeating: 0.5, count: 100)
    #expect(RFDepthRefiner.refine(depth, guide: g, radius: 0, epsilon: 1e-3).near == depth.near)
  }

  @Test func theRadiusFollowsTheSizeOfThePicture() {
    #expect(RFDepthRefiner.radius(forLongSide: 1600) == 8)
    #expect(RFDepthRefiner.radius(forLongSide: 100) == 2)
    #expect(RFDepthRefiner.radius(forLongSide: 3200) == 16)
  }

  @Test func theLumaOfAPictureIsTheGuide() throws {
    let (image, _) = RFTestImage.make(width: 4, height: 2) { x, _ in x < 2 ? (0, 0, 0) : (255, 255, 255) }
    let luma = try #require(RFDepthRefiner.luma(of: image))
    #expect(luma.count == 8 && luma[0] < 0.01 && luma[3] > 0.99)
  }
}
