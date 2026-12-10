import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import HubCore

/// A picture from a per-pixel colour function.
func snapbackPicture(_ w: Int, _ h: Int, _ f: (Int, Int) -> (Int, Int, Int)) -> CGImage {
  var bytes = [UInt8](repeating: 255, count: w * h * 4)
  for y in 0..<h {
    for x in 0..<w {
      let (r, g, b) = f(x, y)
      let i = (y * w + x) * 4
      bytes[i] = UInt8(clamping: r)
      bytes[i + 1] = UInt8(clamping: g)
      bytes[i + 2] = UInt8(clamping: b)
    }
  }
  return CGImage(
    width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
    provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false,
    intent: .defaultIntent)!
}

/// RGB bytes, row by row.
func snapbackBytes(_ image: CGImage) -> [[Int]] {
  var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
  bytes.withUnsafeMutableBytes { buffer in
    let context = CGContext(
      data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
  }
  return (0..<(image.width * image.height)).map { i in (0..<3).map { Int(bytes[i * 4 + $0]) } }
}

/// The same noise every run.
func snapbackNoise(_ x: Int, _ y: Int) -> (Int, Int, Int) {
  func value(_ seed: Int) -> Int {
    var z = UInt64(x &* 73_856_093 ^ y &* 19_349_663 ^ seed &* 83_492_791)
    z = (z ^ (z >> 13)) &* 0x5bd1_e995
    return 70 + Int((z ^ (z >> 15)) % 110)
  }
  return (value(1), value(2), value(3))
}

@Suite struct SnapbackTests {
  private let reference = snapbackPicture(256, 256, snapbackNoise)

  /// The reference drifted by 3 levels everywhere, with the square 64..<128 repainted.
  private var edited: CGImage {
    snapbackPicture(256, 256) { x, y in
      if (64..<128).contains(x) && (64..<128).contains(y) { return (250, 250, 250) }
      let c = snapbackNoise(x, y)
      return (c.0 + 3, c.1 + 3, c.2 + 3)
    }
  }

  @Test func restoresUntouchedPixelsExactly() throws {
    let result = snapbackBytes(try #require(Snapback.apply(output: edited, reference: reference)))
    let original = snapbackBytes(reference)
    for y in 200..<256 {
      for x in 200..<256 { #expect(result[y * 256 + x] == original[y * 256 + x]) }
    }
    var sum = 0
    for y in 90..<100 { for x in 90..<100 { sum += result[y * 256 + x][0] } }
    #expect(sum / 100 > 200)
  }

  @Test func identicalOutputIsTheReference() throws {
    let result = try #require(Snapback.apply(output: reference, reference: reference))
    #expect(snapbackBytes(result) == snapbackBytes(reference))
  }

  /// A mask like `GenerationInputs.mask`: transparent where the picture is regenerated.
  private func mask(_ w: Int, _ h: Int, regenerated: (Int, Int) -> Bool) -> CGImage {
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h { for x in 0..<w where !regenerated(x, y) { bytes[(y * w + x) * 4 + 3] = 255 } }
    return CGImage(
      width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false,
      intent: .defaultIntent)!
  }

  @Test func maskedAreaSurvivesWithoutChange() throws {
    let black = snapbackPicture(64, 64) { _, _ in (0, 0, 0) }
    let white = snapbackPicture(64, 64) { _, _ in (255, 255, 255) }
    let result = snapbackBytes(
      try #require(
        Snapback.apply(
          output: white, reference: black, mask: mask(64, 64) { $0 < 16 && $1 < 16 },
          changeThreshold: 1e9, feather: 0, shadeMatch: false)))
    for y in 0..<64 {
      for x in 0..<64 { #expect(result[y * 64 + x][0] == (x < 16 && y < 16 ? 255 : 0)) }
    }
  }

  /// Outpaint: the margins held a flat fill, and the model may paint something close to it.
  @Test func flatFillUnderTheMaskIsNotRestored() throws {
    let grey = snapbackPicture(256, 256) { _, _ in (128, 128, 128) }
    let output = snapbackPicture(256, 256) { x, _ in x < 128 ? (128, 128, 128) : (133, 133, 133) }
    let result = snapbackBytes(
      try #require(
        Snapback.apply(output: output, reference: grey, mask: mask(256, 256) { x, _ in x >= 128 })))
    for y in stride(from: 0, to: 256, by: 17) {
      #expect(abs(result[y * 256 + 200][0] - 133) <= 1)
      #expect(result[y * 256 + 10][0] == 128)
    }
  }

  @Test func otherSizeGivesNil() {
    let output = snapbackPicture(256, 256) { _, _ in (10, 10, 10) }
    let other = snapbackPicture(300, 200) { _, _ in (10, 10, 10) }
    #expect(Snapback.apply(output: output, reference: other) == nil)
  }

  /// By hand: writes the snapback of `<folder>/reference.png` and `<folder>/output.png`, to compare it with Ideogram's.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["DTHUB_SNAPBACK_PAIR"] != nil))
  func writesAPairForComparison() throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["DTHUB_SNAPBACK_PAIR"] ?? "")
    func read(_ name: String) throws -> CGImage {
      let source = try #require(CGImageSourceCreateWithURL(folder.appendingPathComponent(name) as CFURL, nil))
      return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
    let reference = try read("reference.png")
    let output = try read("output.png")
    let clock = ContinuousClock()
    var result: CGImage?
    let elapsed = clock.measure { result = Snapback.apply(output: output, reference: reference) }
    print("snapback \(output.width)x\(output.height): \(elapsed)")
    let destination = try #require(
      CGImageDestinationCreateWithURL(
        folder.appendingPathComponent("hub.png") as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(result), nil)
    #expect(CGImageDestinationFinalize(destination))
  }
}
