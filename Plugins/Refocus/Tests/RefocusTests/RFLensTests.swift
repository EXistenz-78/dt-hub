import Foundation
import Testing
import simd

@testable import Refocus

@Suite("RFLens")
struct RFLensTests {
  @Test func theStartingLensIsTheOneOfVersionOne() {
    let lens = RFLens()
    #expect(lens.maxBlur == 16 && lens.blades == 0 && lens.rotation == 0 && lens.catEye == 0 && lens.highlights == 0)
  }

  @Test func theValuesStayInTheirRanges() {
    let lens = RFLens(maxBlur: 500, blades: 3, rotation: -90, catEye: 4, highlights: -1)
    #expect(lens.maxBlur == 64 && lens.blades == 5 && lens.rotation == 270 && lens.catEye == 1 && lens.highlights == 0)
    #expect(RFLens(maxBlur: 1, blades: 0).maxBlur == 16 && RFLens(blades: 20).blades == 9)
  }

  @Test func theLargestBlurGrowsWithTheLensAndThePicture() {
    #expect(RFBlurPlan.maxRadius(forLongSide: 1600, lens: RFLens()) == 16)
    #expect(RFBlurPlan.maxRadius(forLongSide: 3200, lens: RFLens(maxBlur: 40)) == 80)
  }
}

@Suite("RFAperture")
struct RFApertureTests {
  /// The row at `dy` of a shape of radius 10 (the table goes from -reach to reach).
  private func row(_ rows: [SIMD2<Float>], _ dy: Int) -> SIMD2<Float> { rows[dy + (rows.count - 1) / 2] }

  @Test func theCircleHasTheRowsOfTheDisc() {
    let rows = RFAperture.rows(radius: 10, blades: 0, rotation: 0)
    #expect(rows.count == 2 * 11 + 1)
    #expect(row(rows, 0) == SIMD2(-10.5, 10.5))
    let six = row(rows, 6)
    #expect(abs(six.y - (10.5 * 10.5 - 36).squareRoot()) < 1e-4 && six.x == -six.y)
    #expect(row(rows, 11).x > row(rows, 11).y, "an empty row has its ends the wrong way round")
  }

  /// A hexagon with a corner to the right is as wide as the circle across the middle and lower than it.
  @Test func aPolygonFitsInTheCircle() {
    let rows = RFAperture.rows(radius: 10, blades: 6, rotation: 0)
    let disc = RFAperture.rows(radius: 10, blades: 0, rotation: 0)
    #expect(abs(row(rows, 0).y - 10.5) < 1e-3 && abs(row(rows, 0).x + 10.5) < 1e-3)
    #expect(row(rows, 10).x > row(rows, 10).y, "its flat top is at 10.5·cos 30° = 9.1")
    for dy in -11...11 where row(rows, dy).x < row(rows, dy).y {
      #expect(row(rows, dy).x >= row(disc, dy).x - 1e-3 && row(rows, dy).y <= row(disc, dy).y + 1e-3)
    }
  }

  /// The engine gathers, so the table is the shape turned by half a turn: a light seen through five blades with a corner
  /// to the right must come out with a corner to the right.
  @Test func theTableIsTheShapeTurnedRound() {
    let rows = RFAperture.rows(radius: 10, blades: 5, rotation: 0)
    #expect(abs(row(rows, 0).x + 10.5) < 1e-3, "the corner is on the left of the table")
    #expect(row(rows, 0).y < 9.5)
  }

  @Test func rotationTurnsTheShape() {
    let still = RFAperture.rows(radius: 10, blades: 6, rotation: 0), turned = RFAperture.rows(radius: 10, blades: 6, rotation: 30)
    #expect(row(turned, 10).x < row(turned, 10).y, "turned by half a side, a corner points up")
    #expect(still != turned)
    let sixth = RFAperture.rows(radius: 10, blades: 6, rotation: 60)
    for (a, b) in zip(still, sixth) where a.x < a.y { #expect(simd_length(a - b) < 1e-2, "a sixth of a turn gives the same hexagon") }
  }
}
