import CoreGraphics
import CoreVideo
import Foundation
import Testing

@testable import Refocus

@Suite("RFDepthEstimator")
struct RFDepthEstimatorTests {
  @Test func theShapeWithTheNearestProportionsIsPicked() {
    func name(_ w: Int, _ h: Int) -> String { RFDepthEstimator.shape(forWidth: w, height: h).name }
    #expect(name(1600, 1200) == "landscape")
    #expect(name(1200, 1600) == "portrait")
    #expect(name(1000, 1000) == "square")
    #expect(name(1600, 900) == "wide")
    #expect(name(900, 1600) == "tall")
    let landscape = RFDepthEstimator.shape(forWidth: 8192, height: 6144)
    #expect(landscape.width == 1036 && landscape.height == 784)
  }

  @Test func aHalfFloatBufferBecomesFloatsExactly() throws {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, 4, 2, kCVPixelFormatType_OneComponent16Half, nil, &buffer)
    let pixels = try #require(buffer)
    CVPixelBufferLockBaseAddress(pixels, [])
    let stride = CVPixelBufferGetBytesPerRow(pixels)
    let values: [[Float16]] = [[0, 0.25, 0.5, 1], [0.125, 0.375, 0.75, 0.0625]]
    for (y, row) in values.enumerated() {
      let base = CVPixelBufferGetBaseAddress(pixels)!.advanced(by: y * stride).assumingMemoryBound(to: Float16.self)
      for (x, value) in row.enumerated() { base[x] = value }
    }
    CVPixelBufferUnlockBaseAddress(pixels, [])
    let map = try RFDepthEstimator.floats(fromHalf: pixels)
    #expect(map.width == 4 && map.height == 2)
    #expect(map.near == values.flatMap { $0.map(Float.init) })
  }

  @Test func anEightBitBufferIsRefused() throws {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(nil, 2, 2, kCVPixelFormatType_OneComponent8, nil, &buffer)
    #expect(throws: RFDepthError.self) { try RFDepthEstimator.floats(fromHalf: buffer!) }
  }

  /// With the real model on this Mac (skipped where it is not downloaded): a picture with a near left and a far right.
  @Test func theRealModelGivesAMapInRangeOfTheRightSize() async throws {
    let store = RFModelStore()
    guard store.isPresent() else { return }  // no model here: nothing to run
    let width = 640, height = 480
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 0.8, green: 0.7, blue: 0.5, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.6, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
    let image = try #require(context.makeImage())
    let map = try await RFDepthEstimator(modelURL: store.compiledURL).estimate(image)
    #expect(map.width == 1036 && map.height == 784)
    #expect(map.near.count == map.width * map.height)
    #expect((map.near.min() ?? -1) >= 0 && (map.near.max() ?? 2) <= 1.0001)
    #expect((map.near.max() ?? 0) > (map.near.min() ?? 1), "a picture with two parts is not flat")
  }
}
