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

  private func coc(_ map: RFDepthMap, focusX: Int, band: Float, max: Float = 16) -> [Float] {
    let focus = RFBlurPlan.focusNearness(map, x: focusX, y: map.height / 2)
    return RFBlurPlan.circleOfConfusion(map, focusNearness: focus, band: band, maxRadius: max)
  }

  @Test func theFocusPlaneIsSharp() {
    let map = ramp()
    let result = coc(map, focusX: 100, band: 0.07)
    #expect(result[10 * map.width + 100] < 0.01)
  }

  @Test func insideTheBandIsSharpAndOutsideIsNot() {
    let map = ramp()
    let result = coc(map, focusX: 100, band: 0.1)  // band 0.1 of the range = 20 columns each side
    #expect(result[10 * map.width + 110] < 0.05)
    #expect(result[10 * map.width + 140] > 1)
  }

  @Test func fullBlurIsReachedAtHalfTheRange() {
    var map = ramp(width: 120, height: 10)
    for y in 0..<10 { for x in 0..<120 { map.near[y * 120 + x] = x < 60 ? 0 : 1 } }
    let result = coc(map, focusX: 10, band: 0.07, max: 16)
    #expect(abs(result[5 * 120 + 110] - 16) < 1e-4)
    #expect(result[5 * 120 + 10] < 1e-4)
  }

  @Test func theBlurGrowsWithTheDistanceFromTheFocus() {
    let map = ramp()
    let result = coc(map, focusX: 20, band: 0.05)
    let row = (0..<map.width).map { result[10 * map.width + $0] }
    for x in 40..<(map.width - 1) { #expect(row[x + 1] >= row[x] - 1e-4, "column \(x)") }
  }

  @Test func aWiderBandMakesAWiderSharpZone() {
    let map = ramp()
    func sharp(_ band: Float) -> Int { coc(map, focusX: 100, band: band).filter { $0 < 0.01 }.count }
    #expect(sharp(0.0) < sharp(0.1))
    #expect(sharp(0.1) < sharp(0.2))
  }

  @Test func aFlatDepthGivesNoBlur() {
    let map = RFDepthMap(width: 30, height: 20, near: [Float](repeating: 0.5, count: 600))
    let result = coc(map, focusX: 15, band: 0.07)
    #expect(result.count == 600)
    #expect(result.allSatisfy { $0 == 0 })
  }

  @Test func aFocusOnACornerOrOnTheSkyStaysValid() {
    let map = ramp()
    for (x, y) in [(0, 0), (map.width - 1, map.height - 1), (0, map.height - 1), (map.width - 1, 0)] {
      let focus = RFBlurPlan.focusNearness(map, x: x, y: y)
      #expect(focus.isFinite && focus >= 0 && focus <= 1)
      let result = RFBlurPlan.circleOfConfusion(map, focusNearness: focus, band: 0.07, maxRadius: 16)
      #expect(result.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 16 })
    }
    var sky = ramp()
    for i in sky.near.indices { sky.near[i] = i % sky.width < 50 ? 0 : sky.near[i] }
    let focus = RFBlurPlan.focusNearness(sky, x: 10, y: 5)
    #expect(focus == 0)
    #expect(RFBlurPlan.circleOfConfusion(sky, focusNearness: focus, band: 0.07, maxRadius: 16).allSatisfy { $0.isFinite })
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
    #expect(RFBlurPlan.defaultBand == 0.07 && RFBlurPlan.maxBand == 0.3)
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
