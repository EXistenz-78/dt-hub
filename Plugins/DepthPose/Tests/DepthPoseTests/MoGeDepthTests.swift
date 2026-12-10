import CoreGraphics
import Foundation
import Testing

@testable import DepthPose

/// Points of a floor-like tilted plane: true depth 6 at the top row, 2 at the bottom, seen with focal 1.5; the stored z
/// lacks a shift of 0.8, as MoGe's does.
enum TiltedPlane {
  static let focal: Float = 1.5
  static let shift: Float = 0.8

  static func points(width: Int, height: Int) -> [Float] {
    let aspect = Float(width) / Float(height)
    let spanX = aspect / (1 + aspect * aspect).squareRoot(), spanY = 1 / (1 + aspect * aspect).squareRoot()
    var points = [Float](repeating: 0, count: width * height * 3)
    for y in 0..<height {
      let depth = 6 - 4 * Float(y) / Float(max(1, height - 1))
      let v = spanY * Float(height - 1) / Float(height) * (2 * Float(y) / Float(max(1, height - 1)) - 1)
      for x in 0..<width {
        let u = spanX * Float(width - 1) / Float(width) * (2 * Float(x) / Float(max(1, width - 1)) - 1)
        let i = y * width + x
        points[i] = u * depth / focal
        points[width * height + i] = v * depth / focal
        points[width * height * 2 + i] = depth - shift
      }
    }
    return points
  }
}

@Suite("MoGeDepth")
struct MoGeDepthTests {
  private func ones(_ count: Int) -> [Float] { [Float](repeating: 1, count: count) }

  @Test func theShiftAndTheFocalAreRecovered() {
    let points = TiltedPlane.points(width: 200, height: 150)
    let found = MoGeDepth.shift(points: points, mask: ones(200 * 150), width: 200, height: 150)
    #expect(abs(found.shift - TiltedPlane.shift) < 0.01, "shift \(found.shift)")
    #expect(abs(found.focal - TiltedPlane.focal) < 0.01, "focal \(found.focal)")
  }

  @Test func nearIsBright() {
    let map = MoGeDepth.map(points: TiltedPlane.points(width: 80, height: 60), mask: ones(4800), width: 80, height: 60)
    #expect(map.width == 80 && map.height == 60)
    #expect(map.colorSpace?.numberOfComponents == 1)
    #expect(Pictures.pixel(map, 40, 59)[0] >= 250)
    #expect(Pictures.pixel(map, 40, 0)[0] <= 6)
    #expect(Pictures.pixel(map, 40, 45)[0] > Pictures.pixel(map, 40, 15)[0])
  }

  @Test func theMaskDimsGraduallyAndBlanksWhatIsOutside() {
    let points = TiltedPlane.points(width: 80, height: 60)
    var mask = ones(4800)
    for y in 0..<60 {
      for x in 0..<10 { mask[y * 80 + x] = 0 }
      for x in 10..<20 { mask[y * 80 + x] = 0.5 }
    }
    let map = MoGeDepth.map(points: points, mask: mask, width: 80, height: 60)
    #expect(Pictures.pixel(map, 5, 50)[0] == 0)
    let full = Pictures.pixel(map, 40, 50)[0], half = Pictures.pixel(map, 15, 50)[0]
    #expect(full > 100 && abs(half * 2 - full) <= 4, "full \(full), half \(half)")
  }

  @Test func nothingValidGivesABlackMapNotACrash() {
    let map = MoGeDepth.map(
      points: [Float](repeating: 0, count: 300), mask: [Float](repeating: 0, count: 100), width: 10, height: 10)
    #expect(Pictures.pixel(map, 5, 5)[0] == 0)
    let found = MoGeDepth.shift(
      points: [Float](repeating: 0, count: 300), mask: [Float](repeating: 0, count: 100), width: 10, height: 10)
    #expect(found.shift == 0 && found.focal == 1)
  }
}
