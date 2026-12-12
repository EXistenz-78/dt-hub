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

  @Test func aZeroRadiusLeavesEveryPixelAsItWas() throws {
    guard let renderer = try renderer() else { return }
    let (image, bytes) = RFTestImage.make(width: 64, height: 64) { x, y in (UInt8(x * 4), UInt8(y * 4), UInt8((x * y) % 256)) }
    let out = try renderer.render(image, coc: [Float](repeating: 0, count: 64 * 64), maxRadius: 16)
    #expect(RFTestImage.bytes(of: out) == bytes)
  }

  @Test func theGPUMatchesTheCPUReference() throws {
    guard let renderer = try renderer() else { return }
    let w = 128, h = 96
    let (image, bytes) = RFTestImage.make(width: w, height: h) { x, y in
      ((x / 8 + y / 8) % 2 == 0 ? 230 : 25, UInt8(x * 2), UInt8(y * 2))
    }
    var coc = [Float](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w { coc[y * w + x] = 8 * Float(x) / Float(w - 1) } }
    let out = RFTestImage.bytes(of: try renderer.render(image, coc: coc, maxRadius: 16))
    let expected = RFReference.render(rgba: bytes, width: w, height: h, coc: coc)
    var total = 0, worst = 0
    for i in stride(from: 0, to: out.count, by: 4) {
      for c in 0..<3 {
        let d = abs(Int(out[i + c]) - Int(expected[i + c]))
        total += d
        worst = max(worst, d)
      }
    }
    let mean = Double(total) / Double(w * h * 3)
    #expect(mean < 2, "mean absolute difference \(mean)")
    #expect(worst <= 12, "worst difference \(worst)")
  }

  @Test func aBrightSquareSpreadsAndKeepsItsLight() throws {
    guard let renderer = try renderer() else { return }
    let size = 96
    let (image, bytes) = RFTestImage.make(width: size, height: size) { x, y in
      (42..<47).contains(x) && (42..<47).contains(y) ? (255, 255, 255) : (0, 0, 0)
    }
    let out = RFTestImage.bytes(of: try renderer.render(image, coc: [Float](repeating: 6, count: size * size), maxRadius: 16))
    func lightness(_ b: [UInt8]) -> Double {
      stride(from: 0, to: b.count, by: 4).reduce(0.0) { $0 + pow(Double(b[$1]) / 255, 2.2) }
    }
    #expect(out[(44 * size + 44) * 4] < 200, "the centre is no longer full white")
    #expect(out[(44 * size + 49) * 4] > 0, "light has spread beyond the square")
    #expect(out[(44 * size + 70) * 4] == 0, "but not further than the radius")
    #expect(abs(lightness(out) / lightness(bytes) - 1) < 0.25)
  }

  @Test func theOutputIsAsBigAsTheInputAndOpaque() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = RFTestImage.make(width: 50, height: 30) { _, _ in (10, 200, 90) }
    let out = try renderer.render(image, coc: [Float](repeating: 3, count: 1500), maxRadius: 16)
    #expect(out.width == 50 && out.height == 30)
    let bytes = RFTestImage.bytes(of: out)
    #expect(stride(from: 3, to: bytes.count, by: 4).allSatisfy { bytes[$0] == 255 })
  }

  @Test func aWrongSizedRadiusMapIsRefused() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = RFTestImage.make(width: 10, height: 10) { _, _ in (0, 0, 0) }
    #expect(throws: RFRenderer.Failure.self) { try renderer.render(image, coc: [0, 0], maxRadius: 16) }
  }

  @Test func aBigPictureIsRenderedAndTheTimeIsLogged() throws {
    guard let renderer = try renderer() else { return }
    let w = 1600, h = 1067
    let (image, _) = RFTestImage.make(width: w, height: h) { x, y in (UInt8(x % 256), UInt8(y % 256), UInt8((x + y) % 256)) }
    var coc = [Float](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w { coc[y * w + x] = 16 * Float(x) / Float(w) } }
    _ = try renderer.render(image, coc: coc, maxRadius: 16)  // warm
    let start = ContinuousClock.now
    let out = try renderer.render(image, coc: coc, maxRadius: 16)
    let elapsed = ContinuousClock.now - start
    print("Refocus render 1600x1067: \(elapsed)")
    #expect(out.width == w && out.height == h)
    #expect(elapsed < .seconds(1))
  }

  /// A white square on black, 64×32, the square at x 24..<40, y 8..<24.
  private func squareScene() -> (CGImage, [UInt8]) {
    RFTestImage.make(width: 64, height: 32) { x, y in
      (24..<40).contains(x) && (8..<24).contains(y) ? (255, 255, 255) : (0, 0, 0)
    }
  }

  private func level(_ bytes: [UInt8], _ x: Int, _ y: Int, width: Int = 64) -> Int { Int(bytes[(y * width + x) * 4]) }

  @Test func aBlurredForegroundSpillsOverASharpBackground() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = squareScene()
    // The square is the foreground (negative radius), the black around it is sharp.
    var coc = [Float](repeating: 0, count: 64 * 32)
    for y in 8..<24 { for x in 24..<40 { coc[y * 64 + x] = -8 } }
    let out = RFTestImage.bytes(of: try renderer.render(image, coc: coc, maxRadius: 16))
    #expect(level(out, 42, 16) > 20, "just outside the square the background shows its light: \(level(out, 42, 16))")
    #expect(level(out, 52, 16) == 0, "far outside, beyond the reach, nothing")
  }

  @Test func aBlurredBackgroundDoesNotSpillOverASharpSubject() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = squareScene()
    // The square is sharp and in focus, the black around it is blurred and behind.
    var coc = [Float](repeating: 8, count: 64 * 32)
    for y in 8..<24 { for x in 24..<40 { coc[y * 64 + x] = 0 } }
    let out = RFTestImage.bytes(of: try renderer.render(image, coc: coc, maxRadius: 16))
    #expect(level(out, 24, 16) == 255 && level(out, 25, 16) == 255, "the edge of the subject stays as it is")
    #expect(level(out, 39, 16) == 255 && level(out, 30, 8) == 255)
  }

  @Test func theBodyOfABlurredForegroundKeepsItsColour() throws {
    guard let renderer = try renderer() else { return }
    let (image, _) = squareScene()
    var coc = [Float](repeating: 0, count: 64 * 32)
    for y in 8..<24 { for x in 24..<40 { coc[y * 64 + x] = -4 } }
    let out = RFTestImage.bytes(of: try renderer.render(image, coc: coc, maxRadius: 16))
    #expect(level(out, 32, 16) >= 250, "its middle is still white: \(level(out, 32, 16))")
  }

  /// The edge of a near object passes through depths close to the focus, so its pixels get a tiny radius: a dark outline
  /// would stay sharp around a blurred hand. They must blur with the object.
  @Test func theThinEdgeOfABlurredForegroundIsBlurredToo() throws {
    guard let renderer = try renderer() else { return }
    // White body at x 25..<40, a 1-pixel black rim at x 24 (and 40), black background around.
    let (image, bytes) = RFTestImage.make(width: 64, height: 32) { x, y in
      (25..<40).contains(x) && (8..<24).contains(y) ? (255, 255, 255) : (0, 0, 0)
    }
    var coc = [Float](repeating: 0, count: 64 * 32)
    for y in 8..<24 {
      for x in 25..<40 { coc[y * 64 + x] = -10 }
      coc[y * 64 + 24] = -0.2
      coc[y * 64 + 40] = -0.2
    }
    let out = RFTestImage.bytes(of: try renderer.render(image, coc: coc, maxRadius: 16))
    #expect(level(out, 24, 16) > 60, "the rim takes the body's light: \(level(out, 24, 16))")
    let expected = RFReference.render(rgba: bytes, width: 64, height: 32, coc: coc)
    #expect(abs(Int(out[(16 * 64 + 24) * 4]) - Int(expected[(16 * 64 + 24) * 4])) <= 12, "the CPU reference agrees")
  }

  /// A near object blurred over a sharp (or only slightly blurred, also near) background fades out into it, like a real
  /// out-of-focus object: about half-transparent at its edge, then more and more so, with no jump. Taking every foreground
  /// sample at full weight made it opaque and then end at the reach of the blur.
  @Test(arguments: [Float(0), -3]) func aBlurredForegroundFadesOutOverItsSurroundings(surround: Float) throws {
    guard let renderer = try renderer() else { return }
    let (image, bytes) = RFTestImage.make(width: 96, height: 32) { x, y in
      (24..<40).contains(x) && (8..<24).contains(y) ? (255, 255, 255) : (0, 0, 0)
    }
    var coc = [Float](repeating: surround, count: 96 * 32)
    for y in 8..<24 { for x in 24..<40 { coc[y * 96 + x] = -12 } }
    let out = RFTestImage.bytes(of: try renderer.render(image, coc: coc, maxRadius: 16))
    let row = (40...56).map { level(out, $0, 16, width: 96) }
    #expect(row[1] > 90 && row[1] < 215, "half-transparent just outside the edge: \(row)")
    #expect(zip(row, row.dropFirst()).allSatisfy { $1 <= $0 + 2 }, "it only fades: \(row)")
    #expect(zip(row, row.dropFirst()).allSatisfy { $0 - $1 <= 45 }, "with no jump: \(row)")
    #expect(row.last! < 8, "and is gone beyond its reach: \(row)")
    let expected = RFReference.render(rgba: bytes, width: 96, height: 32, coc: coc)
    let off = (16 * 96 + 41) * 4
    #expect(abs(Int(out[off]) - Int(expected[off])) <= 12, "the CPU reference agrees")
  }

  @Test func theGPUMatchesTheCPUReferenceOnASignedMap() throws {
    guard let renderer = try renderer() else { return }
    let w = 96, h = 64
    let (image, bytes) = RFTestImage.make(width: w, height: h) { x, y in
      ((x / 6 + y / 6) % 2 == 0 ? 230 : 25, UInt8(x * 2), UInt8(y * 3))
    }
    var coc = [Float](repeating: 0, count: w * h)
    // Foreground blurred on the left, sharp in the middle, background blurred on the right.
    for y in 0..<h { for x in 0..<w { coc[y * w + x] = 10 * (Float(x) - 48) / 48 } }
    let out = RFTestImage.bytes(of: try renderer.render(image, coc: coc, maxRadius: 16))
    let expected = RFReference.render(rgba: bytes, width: w, height: h, coc: coc)
    var total = 0, worst = 0
    for i in stride(from: 0, to: out.count, by: 4) {
      for c in 0..<3 {
        let d = abs(Int(out[i + c]) - Int(expected[i + c]))
        total += d
        worst = max(worst, d)
      }
    }
    let mean = Double(total) / Double(w * h * 3)
    #expect(mean < 2, "mean absolute difference \(mean)")
    #expect(worst <= 16, "worst difference \(worst)")
  }
}
