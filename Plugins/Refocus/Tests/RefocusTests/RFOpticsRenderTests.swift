import CoreGraphics
import Foundation
import Metal
import Testing

@testable import Refocus

/// The shape of the blur on the GPU, seen through points of light on black.
@Suite("RFOpticsRender")
struct RFOpticsRenderTests {
  private func renderer() throws -> RFRenderer? {
    guard MTLCreateSystemDefaultDevice() != nil else { return nil }
    return try RFRenderer()
  }

  /// A square picture, black but for 3×3 white lights at the given places, all of it in one level of the given radius.
  private func render(
    side: Int = 81, lights: [(Int, Int)], radius: Float = 20, lens: RFLens, around: UInt8 = 0
  ) throws -> (Int, Int) -> Int {
    let renderer = try #require(try renderer())
    let (image, _) = RFTestImage.make(width: side, height: side) { x, y in
      lights.contains { abs($0.0 - x) <= 1 && abs($0.1 - y) <= 1 } ? (255, 255, 255) : (around, around, around)
    }
    var radii = [Float](repeating: 0, count: 64)
    radii[5] = radius
    let out = RFTestImage.bytes(
      of: try renderer.render(image, levels: [UInt8](repeating: 5, count: side * side), radii: radii, optics: RFOptics(lens: lens)))
    return { x, y in Int(out[(y * side + x) * 4]) }
  }

  @Test func aRoundDiaphragmMakesARoundSpot() throws {
    guard try renderer() != nil else { return }
    let at = try render(lights: [(40, 40)], lens: RFLens())
    #expect(at(58, 40) > 8 && at(40, 58) > 8 && at(22, 40) > 8)
    #expect(at(56, 56) == 0, "outside the disc")
  }

  @Test func aSixBladedOneMakesAHexagon() throws {
    guard try renderer() != nil else { return }
    let at = try render(lights: [(40, 40)], lens: RFLens(blades: 6))
    #expect(at(59, 40) > 8 && at(21, 40) > 8, "corners to the right and to the left")
    #expect(at(40, 59) == 0 && at(40, 21) == 0, "flat above and below")
    #expect(at(40, 56) > 8)
  }

  @Test func thePointOfAPentagonComesOutOnTheRightSide() throws {
    guard try renderer() != nil else { return }
    let at = try render(lights: [(40, 40)], lens: RFLens(blades: 5))
    #expect(at(59, 40) > 8, "the corner")
    #expect(at(21, 40) == 0, "a side is opposite it")
  }

  @Test func catsEyeSqueezesTheSpotsTowardsTheCornersOnly() throws {
    guard try renderer() != nil else { return }
    let at = try render(side: 201, lights: [(30, 30), (100, 100)], lens: RFLens(catEye: 1))
    // In the middle the spot stays round.
    #expect(at(114, 100) > 8 && at(110, 110) > 8 && at(90, 90) > 8)
    // Near a corner it is narrow along the line to the corner and long across it.
    // 18 px from the light: a round spot of 20 px lights all four of these.
    #expect(at(43, 17) > 8 && at(17, 43) > 8, "across")
    #expect(at(17, 17) == 0 && at(43, 43) == 0, "along")
  }

  /// A full-size render goes in bands: each must squeeze as the whole picture would.
  @Test func aBandIsSqueezedAsItsPlaceInTheFrameAsks() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = RFTestImage.make(width: 121, height: 160) { x, y in
      (x % 30 < 3 && y % 40 < 3) ? (255, 255, 255) : (0, 0, 0)
    }
    var radii = [Float](repeating: 0, count: 64)
    radii[5] = 14
    let lens = RFLens(blades: 6, catEye: 1)
    let levels = [UInt8](repeating: 5, count: 121 * 160)
    let whole = RFTestImage.bytes(of: try renderer.render(image, levels: levels, radii: radii, optics: RFOptics(lens: lens)))
    let slice = try #require(image.cropping(to: CGRect(x: 0, y: 60, width: 121, height: 100)))
    let band = RFTestImage.bytes(
      of: try renderer.render(
        slice, levels: [UInt8](repeating: 5, count: 121 * 100), radii: radii,
        optics: RFOptics(lens: lens, originY: 60, frameWidth: 121, frameHeight: 160)))
    var worst = 0
    for y in 20..<100 { for x in 0..<121 { worst = max(worst, abs(Int(band[(y * 121 + x) * 4]) - Int(whole[((y + 60) * 121 + x) * 4]))) } }
    #expect(worst <= 2, "worst difference \(worst)")
  }

  @Test func highlightsMakeALightAShiningSpot() throws {
    guard try renderer() != nil else { return }
    let plain = try render(lights: [(40, 40)], lens: RFLens())
    let shining = try render(lights: [(40, 40)], lens: RFLens(highlights: 1))
    #expect(shining(50, 40) > plain(50, 40) * 2, "\(plain(50, 40)) then \(shining(50, 40))")
  }

  @Test func highlightsLeaveGreyAndTheSharpZoneAlone() throws {
    guard try renderer() != nil else { return }
    let grey = try render(lights: [], lens: RFLens(highlights: 1), around: 140)
    #expect(abs(grey(40, 40) - 140) <= 1)
    let sharp = try render(lights: [(40, 40)], radius: 0, lens: RFLens(highlights: 1), around: 140)
    #expect(sharp(40, 40) == 255 && abs(sharp(10, 10) - 140) <= 1)
  }

  @Test func aLampBlurredWideStaysABrightDisc() throws {
    guard try renderer() != nil else { return }
    let at = try render(lights: [(40, 40)], lens: RFLens(highlights: 1))
    #expect(at(40, 40) > 100 && at(52, 40) > 100, "\(at(40, 40))")
  }

  /// The slider is felt all along its way, not only at the end.
  @Test func theMiddleOfTheLightsSliderIsFelt() throws {
    guard try renderer() != nil else { return }
    let spot = try [Float(0), 0.4, 0.7, 1].map { try render(lights: [(40, 40)], lens: RFLens(highlights: $0))(40, 40) }
    #expect(Double(spot[1]) > Double(spot[0]) * 1.4, "\(spot)")
    #expect(Double(spot[2]) > Double(spot[1]) * 1.4, "\(spot)")
    #expect(Double(spot[3]) > Double(spot[2]) * 1.3, "\(spot)")
  }

  /// A pale sky or a white wall is not a lamp: blurred, it must keep its own tone.
  @Test func highlightsLeaveAFlatBrightAreaAsItIs() throws {
    guard try renderer() != nil else { return }
    for tone in [UInt8(200), 225, 245] {
      let at = try render(lights: [], lens: RFLens(highlights: 1), around: tone)
      #expect(abs(at(40, 40) - Int(tone)) <= 1, "\(tone) became \(at(40, 40))")
    }
  }

  @Test func theLargestShapesAreStillQuick() throws {
    guard let renderer = try renderer() else { return }
    let w = 1600, h = 1067
    let (image, _) = RFTestImage.make(width: w, height: h) { x, y in (UInt8(x % 256), UInt8(y % 256), UInt8((x + y) % 256)) }
    var levels = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w { levels[y * w + x] = UInt8(y * 64 / h) } }
    let lens = RFLens(maxBlur: 64, blades: 6, catEye: 0.7, highlights: 0.5)
    let radii = RFBlurPlan.radii(focusLevel: 32, curve: .defaultBlur, maxRadius: 64)
    _ = try renderer.render(image, levels: levels, radii: radii, optics: RFOptics(lens: lens))
    let start = ContinuousClock.now
    let out = try renderer.render(image, levels: levels, radii: radii, optics: RFOptics(lens: lens))
    print("Refocus lens render 1600x1067 at 64 px: \(ContinuousClock.now - start)")
    #expect(out.width == w)
  }
}
