import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Refocus

@Suite("RFImage")
struct RFImageTests {
  /// A PNG of `width × height` pixels carrying an EXIF/TIFF orientation.
  static func png(width: Int, height: Int, orientation: Int) -> Data {
    let (image, _) = RFTestImage.make(width: width, height: height) { x, _ in (UInt8(x * 255 / max(width - 1, 1)), 80, 20) }
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
    CGImageDestinationFinalize(destination)
    return data as Data
  }

  @Test func theOrientationOfAPhoneIsApplied() throws {
    let loaded = try #require(RFImage.load(data: Self.png(width: 40, height: 20, orientation: 6)))
    #expect(loaded.width == 20 && loaded.height == 40, "a picture stored sideways is loaded upright")
  }

  @Test func anUpsideUpPictureIsLoadedAtItsOwnSize() throws {
    let loaded = try #require(RFImage.load(data: Self.png(width: 90, height: 60, orientation: 1)))
    #expect(loaded.width == 90 && loaded.height == 60)
  }

  @Test func somethingThatIsNotAPictureGivesNothing() {
    #expect(RFImage.load(data: Data("hello".utf8)) == nil)
    #expect(RFImage.load(data: Data()) == nil)
    #expect(RFImage.load(file: URL(fileURLWithPath: "/nonexistent/none.png")) == nil)
  }

  @Test func aFileIsLoadedLikeData() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("rf-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: url) }
    try Self.png(width: 30, height: 10, orientation: 8).write(to: url)
    let loaded = try #require(RFImage.load(file: url))
    #expect(loaded.width == 10 && loaded.height == 30)
  }

  @Test func resizingKeepsTheProportionsAndNeverEnlarges() throws {
    let (image, _) = RFTestImage.make(width: 400, height: 200) { _, _ in (1, 2, 3) }
    let small = try #require(RFImage.resized(image, longSide: 100))
    #expect(small.width == 100 && small.height == 50)
    let same = try #require(RFImage.resized(image, longSide: 1000))
    #expect(same.width == 400 && same.height == 200)
  }

  @Test func aDepthMapIsResampledToAnotherSize() {
    var near = [Float](repeating: 0, count: 8 * 4)
    for y in 0..<4 { for x in 0..<8 { near[y * 8 + x] = Float(x) / 7 } }
    let map = RFDepthMap(width: 8, height: 4, near: near)
    let bigger = RFImage.resample(map, toWidth: 32, height: 16)
    #expect(bigger.width == 32 && bigger.height == 16 && bigger.near.count == 512)
    #expect(bigger.near.allSatisfy { $0 >= -0.01 && $0 <= 1.01 })
    #expect(bigger.near[8 * 32 + 2] < bigger.near[8 * 32 + 29], "still grows from left to right")
    let flat = RFImage.resample(RFDepthMap(width: 4, height: 4, near: [Float](repeating: 0.4, count: 16)), toWidth: 9, height: 7)
    #expect(flat.near.allSatisfy { abs($0 - 0.4) < 1e-4 })
  }

  @Test func aPNGIsMadeOfAnImage() throws {
    let (image, _) = RFTestImage.make(width: 12, height: 8) { _, _ in (9, 9, 9) }
    let png = try #require(RFImage.png(image))
    let back = try #require(RFImage.load(data: png))
    #expect(back.width == 12 && back.height == 8)
  }
}
