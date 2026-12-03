import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import HubCore

@Suite("Float TIFF twin")
struct FloatTIFFTests {
  private let folder: URL

  init() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  private func image() throws -> CGImage {
    let pixels: [Float] = [-0.1, 0.5, 1.1, 1]
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue
      | CGBitmapInfo.byteOrder32Little.rawValue)
    let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
    let provider = try #require(CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData))
    return try #require(CGImage(
      width: 1, height: 1, bitsPerComponent: 32, bitsPerPixel: 128, bytesPerRow: 16,
      space: space, bitmapInfo: info, provider: provider,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent))
  }

  private var png: URL { folder.appendingPathComponent("a.png") }
  private var tiff: URL { folder.appendingPathComponent("a.tiff") }

  @Test func writesTwinWithSameName() throws {
    #expect(try FloatTIFF.write(image(), besides: png) == tiff)
    #expect(FloatTIFF.exists(besides: png))
    let source = try #require(CGImageSourceCreateWithURL(tiff as CFURL, nil))
    let read = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(read.bitsPerComponent == 32)
    var out = [Float](repeating: 0, count: 4)
    let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
    try out.withUnsafeMutableBytes { bytes in
      let context = try #require(CGContext(
        data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 32, bytesPerRow: 16,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue
          | CGBitmapInfo.byteOrder32Little.rawValue))
      context.draw(read, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    #expect(abs(out[0] + 0.1) < 0.001)
    #expect(abs(out[2] - 1.1) < 0.001)
  }

  @Test func neverOverwrites() throws {
    try Data("mine".utf8).write(to: tiff)
    #expect(throws: ImageStoreError.self) { try FloatTIFF.write(image(), besides: png) }
    #expect(try Data(contentsOf: tiff) == Data("mine".utf8))
    #expect(!FloatTIFF.exists(besides: png))
  }

  @Test func trashTakesOwnTwin() throws {
    try Data("png".utf8).write(to: png)
    try FloatTIFF.write(image(), besides: png)
    try PNGImageStore(folder: folder).trash(png)
    #expect(!FileManager.default.fileExists(atPath: tiff.path))
  }

  @Test func trashLeavesForeignTiff() throws {
    try Data("png".utf8).write(to: png)
    try Data("mine".utf8).write(to: tiff)
    try PNGImageStore(folder: folder).trash(png)
    #expect(FileManager.default.fileExists(atPath: tiff.path))
  }

  @Test func settingIsOffByDefault() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let store = OutputSettingsStore(defaults: defaults)
    #expect(!store.savesFloatTIFF())
    store.setSavesFloatTIFF(true)
    #expect(store.savesFloatTIFF())
  }
}
