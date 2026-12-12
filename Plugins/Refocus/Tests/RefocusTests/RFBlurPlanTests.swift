import Foundation
import Testing

@testable import Refocus

@Suite("RFBlurPlan")
struct RFBlurPlanTests {
  /// A map whose nearness grows from 0 (left) to 1 (right), the same on every row.
  private func ramp(width: Int = 200, height: Int = 20) -> RFDepthMap {
    var near = [Float](repeating: 0, count: width * height)
    for y in 0..<height { for x in 0..<width { near[y * width + x] = Float(x) / Float(width - 1) } }
    return RFDepthMap(width: width, height: height, near: near)
  }

  @Test func aPixelBelongsToOneLevelFromItsByte() {
    let map = RFDepthMap(width: 6, height: 1, near: [0, 3.9 / 255, 4.0 / 255, 7.99 / 255, 0.5, 1])
    #expect(RFBlurPlan.levels(map) == [0, 0, 1, 1, 31, 63], "byte = near*255 cut to a whole number, level = byte / 4")
    #expect(RFBlurPlan.levelCount == 64)
  }

  @Test func theRadiusComesFromTheCurveAroundTheLevelInFocus() {
    let curve = RFCurve([(-10, 1), (0, 0), (10, 0.5)])
    let radii = RFBlurPlan.radii(focusLevel: 20, curve: curve, maxRadius: 16)
    #expect(radii.count == 64 && radii[20] == 0)
    #expect(radii[10] == 16 && radii[0] == 16, "flat beyond the curve's end")
    #expect(abs(radii[30] - 8) < 1e-4 && abs(radii[63] - 8) < 1e-4)
    #expect(RFBlurPlan.radii(focusLevel: 40, curve: curve, maxRadius: 16)[40] == 0, "the curve slides with the focus")
  }

  @Test func aRadiusUnderHalfAPixelIsNoBlur() {
    let radii = RFBlurPlan.radii(focusLevel: 0, curve: RFCurve([(0, 0.02), (63, 0.02)]), maxRadius: 16)
    #expect(radii.allSatisfy { $0 == 0 })
  }

  @Test func theDefaultCurveKeepsALittleZoneSharp() {
    let radii = RFBlurPlan.radii(focusLevel: 32, curve: .defaultBlur, maxRadius: 16)
    for k in 28...36 { #expect(radii[k] == 0, "level \(k)") }
    #expect(radii[0] == 16 && radii[63] > 14)
  }

  @Test func theDepthCurveMovesPixelsToOtherLevels() {
    let map = RFDepthMap(width: 3, height: 1, near: [0, 0.25, 1])
    #expect(RFBlurPlan.levels(map, curve: .identity) == RFBlurPlan.levels(map))
    #expect(RFBlurPlan.levels(map, curve: RFCurve([(0, 0), (0.25, 0.75), (1, 1)])) == [0, 47, 63])
    #expect(RFBlurPlan.levels(map, curve: RFCurve([(0, 1), (1, 0)]))[0] == 63, "a curve may turn the depth over")
  }

  @Test func theLevelInFocusIsReadThroughTheDepthCurve() {
    let map = RFDepthMap(width: 20, height: 20, near: [Float](repeating: 0.25, count: 400))
    #expect(RFBlurPlan.focusLevel(map, x: 5, y: 5, curve: .identity) == 15)
    #expect(RFBlurPlan.focusLevel(map, x: 5, y: 5, curve: RFCurve([(0, 0), (0.25, 0.75), (1, 1)])) == 47)
  }

  @Test func theFocusNearnessIsTheMedianOfTheWindowClampedToTheMap() {
    var map = RFDepthMap(width: 40, height: 40, near: [Float](repeating: 0.3, count: 1600))
    map.near[20 * 40 + 20] = 0.9  // one outlier at the click
    #expect(RFBlurPlan.focusNearness(map, x: 20, y: 20) == 0.3)
    #expect(RFBlurPlan.focusNearness(map, x: -5, y: 100) == 0.3, "outside the map: clamped to its edge")
  }

  @Test func theRadiusScalesWithTheLongSide() {
    #expect(RFBlurPlan.maxRadius(forLongSide: 1600) == 16)
    #expect(RFBlurPlan.maxRadius(forLongSide: 3200) == 32)
    #expect(RFBlurPlan.maxRadius(forLongSide: 800) == 8)
  }

  @Test func aRadiusMapIsExpandedToTheFullSizeWithTheRadiiScaled() {
    let small = [Float](repeating: 4, count: 6 * 4)
    let rows = RFBlurPlan.expand(small, width: 6, height: 4, toWidth: 12, toHeight: 8, rows: 2..<5, radiusScale: 2)
    #expect(rows.count == 3 * 12)
    #expect(rows.allSatisfy { abs($0 - 8) < 1e-5 }, "the same radius, in pixels twice as big")
  }

  @Test func anExpandedMapKeepsTheOrderOfTheOriginal() {
    var small = [Float](repeating: 0, count: 5 * 2)
    for y in 0..<2 { for x in 0..<5 { small[y * 5 + x] = Float(x) } }
    let row = RFBlurPlan.expand(small, width: 5, height: 2, toWidth: 20, toHeight: 8, rows: 0..<1, radiusScale: 1)
    for x in 0..<19 { #expect(row[x + 1] >= row[x] - 1e-5) }
    #expect(row[0] == 0 && abs(row[19] - 4) < 1e-5)
  }

}
