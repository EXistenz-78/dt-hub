import CoreGraphics
import Foundation
import Metal
import Testing

@testable import Refocus

@Suite("RFRenderer")
struct RFRendererTests {
  private func renderer() throws -> RFRenderer? {
    guard MTLCreateSystemDefaultDevice() != nil else { return nil }  // no GPU here: nothing to run
    return try RFRenderer()
  }

  /// Level `far` everywhere, level `near` inside x 24..<40, y 8..<24; the radius of each of the two.
  private func layered(width: Int = 64, far: UInt8 = 10, near: UInt8 = 50, farRadius: Float, nearRadius: Float) -> ([UInt8], [Float]) {
    var levels = [UInt8](repeating: far, count: width * 32)
    for y in 8..<24 { for x in 24..<40 { levels[y * width + x] = near } }
    var radii = [Float](repeating: 0, count: 64)
    radii[Int(far)] = farRadius
    radii[Int(near)] = nearRadius
    return (levels, radii)
  }

  private func squareScene(width: Int = 64, around: UInt8 = 0) -> (CGImage, [UInt8]) {
    RFTestImage.make(width: width, height: 32) { x, y in
      (24..<40).contains(x) && (8..<24).contains(y) ? (255, 255, 255) : (around, around, around)
    }
  }

  private func level(_ bytes: [UInt8], _ x: Int, _ y: Int, width: Int = 64) -> Int { Int(bytes[(y * width + x) * 4]) }

  @Test func levelsWithNoRadiusLeaveEveryPixelAsItWas() throws {
    guard let renderer = try renderer() else { return }
    let (image, bytes) = RFTestImage.make(width: 64, height: 64) { x, y in (UInt8(x * 4), UInt8(y * 4), UInt8((x * y) % 256)) }
    let levels = (0..<64 * 64).map { UInt8($0 % 64) }
    let out = RFTestImage.bytes(of: try renderer.render(image, levels: levels, radii: [Float](repeating: 0, count: 64)))
    #expect(zip(out, bytes).allSatisfy { abs(Int($0) - Int($1)) <= 1 })
  }

  @Test func theGPUMatchesTheCPUReference() throws {
    guard let renderer = try renderer() else { return }
    let w = 96, h = 64
    let (image, bytes) = RFTestImage.make(width: w, height: h) { x, y in
      ((x / 6 + y / 6) % 2 == 0 ? 230 : 25, UInt8(x * 2), UInt8(y * 3))
    }
    var levels = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w { levels[y * w + x] = UInt8((x / 12 * 9 + (y > 40 ? 3 : 0)) % 64) } }
    let radii = RFBlurPlan.radii(focusLevel: 27, curve: .defaultBlur, maxRadius: 11.3)
    let out = RFTestImage.bytes(of: try renderer.render(image, levels: levels, radii: radii))
    let expected = RFReference.render(rgba: bytes, width: w, height: h, levels: levels, radii: radii)
    let differences = zip(out, expected).map { abs(Int($0) - Int($1)) }
    #expect(differences.max()! <= 3, "worst difference \(differences.max()!)")
  }

  @Test func aBlurredNearLayerFadesOutOverASharpBackground() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = squareScene(width: 96)
    var (levels, radii) = layered(width: 96, farRadius: 0, nearRadius: 12)
    let out = RFTestImage.bytes(of: try renderer.render(image, levels: levels, radii: radii))
    let row = (40...56).map { level(out, $0, 16, width: 96) }
    #expect(row[0] > 90 && row[0] < 215, "half-transparent just outside the edge: \(row)")
    #expect(zip(row, row.dropFirst()).allSatisfy { $1 <= $0 + 1 && $0 - $1 <= 45 }, "it only fades, with no jump: \(row)")
    #expect(row.last! < 8, "gone beyond its reach: \(row)")
    _ = (levels.removeAll(), radii.removeAll())
  }

  @Test func aBlurredFarLayerDoesNotSpreadOverASharpSubject() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = squareScene()
    let (levels, radii) = layered(farRadius: 8, nearRadius: 0)
    let out = RFTestImage.bytes(of: try renderer.render(image, levels: levels, radii: radii))
    #expect(level(out, 24, 16) == 255 && level(out, 39, 16) == 255 && level(out, 30, 8) == 255)
    #expect(level(out, 23, 16) <= 1 && level(out, 40, 16) <= 1, "and the subject does not glow into what is behind")
  }

  @Test func aLevelDoesNotTakeTheColoursOfTheOthers() throws {
    guard let renderer = try renderer() else { return }
    // A sharp bright subject on an even grey background: the background stays even right up to the edge.
    let (image, _) = squareScene(around: 90)
    let (levels, radii) = layered(farRadius: 10, nearRadius: 0)
    let out = RFTestImage.bytes(of: try renderer.render(image, levels: levels, radii: radii))
    for x in [0, 16, 23, 40, 47] { #expect(abs(level(out, x, 16) - 90) <= 1, "x=\(x): \(level(out, x, 16))") }
  }

  @Test func theOutputIsAsBigAsTheInputAndOpaque() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = RFTestImage.make(width: 50, height: 30) { _, _ in (10, 200, 90) }
    let out = try renderer.render(image, levels: [UInt8](repeating: 5, count: 1500), radii: [Float](repeating: 3, count: 64))
    #expect(out.width == 50 && out.height == 30)
    let bytes = RFTestImage.bytes(of: out)
    #expect(stride(from: 0, to: bytes.count, by: 4).allSatisfy { abs(Int(bytes[$0 + 1]) - 200) <= 1 && bytes[$0 + 3] == 255 })
  }

  @Test func wrongSizesAreRefused() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = RFTestImage.make(width: 10, height: 10) { _, _ in (0, 0, 0) }
    let radii = [Float](repeating: 0, count: 64)
    #expect(throws: RFRenderer.Failure.self) { try renderer.render(image, levels: [0, 0], radii: radii) }
    #expect(throws: RFRenderer.Failure.self) { try renderer.render(image, levels: [UInt8](repeating: 0, count: 100), radii: [0]) }
  }

  @Test func aBigPictureIsRenderedAndTheTimeIsLogged() throws {
    guard let renderer = try renderer() else { return }
    let w = 1600, h = 1067
    let (image, _) = RFTestImage.make(width: w, height: h) { x, y in (UInt8(x % 256), UInt8(y % 256), UInt8((x + y) % 256)) }
    var levels = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w { levels[y * w + x] = UInt8(y * 64 / h) } }
    let radii = RFBlurPlan.radii(focusLevel: 32, curve: .defaultBlur, maxRadius: 16)
    _ = try renderer.render(image, levels: levels, radii: radii)  // warm
    let start = ContinuousClock.now
    let out = try renderer.render(image, levels: levels, radii: radii)
    let elapsed = ContinuousClock.now - start
    print("Refocus render 1600x1067: \(elapsed)")
    #expect(out.width == w && out.height == h)
    #expect(elapsed < .seconds(2))
  }
}
