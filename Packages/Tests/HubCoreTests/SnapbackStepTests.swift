import CoreGraphics
import Foundation
import HubKit
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import HubCore

@Suite struct SnapbackStepTests {
  private let canvas = snapbackPicture(256, 256, snapbackNoise)
  /// The canvas drifted by 3 levels, with a square repainted.
  private let result = snapbackPicture(256, 256) { x, y in
    if (64..<128).contains(x) && (64..<128).contains(y) { return (250, 250, 250) }
    let c = snapbackNoise(x, y)
    return (c.0 + 3, c.1 + 3, c.2 + 3)
  }

  private func png(_ image: CGImage) -> Data {
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
  }

  private func corner(_ image: CGImage) -> [Int] { snapbackBytes(image)[255 * 256 + 255] }

  /// Ideogram 4.6 is the editing model and has a family of its own; Ideogram 4 does not edit.
  @Test func onlyIdeogram46HasSnapback() {
    #expect(SnapbackStep.applies(family: "ideogram_4.6", editModel: true))
    #expect(!SnapbackStep.applies(family: "ideogram_4", editModel: true))
  }

  @Test func nothingToDo() {
    let inputs = GenerationInputs(image: canvas)
    #expect(SnapbackStep.make(enabled: false, family: "ideogram_4.6", editModel: true, inputs: inputs) == nil)
    #expect(SnapbackStep.make(enabled: true, family: "flux2", editModel: true, inputs: inputs) == nil)
    #expect(SnapbackStep.make(enabled: true, family: "ideogram_4.6", editModel: false, inputs: inputs) == nil)
    #expect(SnapbackStep.make(enabled: true, family: "ideogram_4.6", editModel: true, inputs: .none) == nil)
  }

  @Test func theCanvasIsTheReference() throws {
    let step = try #require(
      SnapbackStep.make(enabled: true, family: "ideogram_4.6", editModel: true, inputs: GenerationInputs(image: canvas)))
    #expect(corner(step(result)) == corner(canvas))
  }

  @Test func withoutACanvasTheFirstMoodboardPictureOfTheSameSize() throws {
    let off = GenerationHint(imageData: png(snapbackPicture(256, 256) { _, _ in (0, 0, 0) }), weight: 0)
    let inputs = GenerationInputs(hints: [off, GenerationHint(imageData: png(canvas))])
    let step = try #require(SnapbackStep.make(enabled: true, family: "ideogram_4.6", editModel: true, inputs: inputs))
    #expect(corner(step(result)) == corner(canvas))
  }

  /// A flat fill leaves `mask` nil; the margins still must not come back over what the model painted there.
  @Test func marginsOfAFlatFillAreNotRestored() throws {
    let grey = snapbackPicture(256, 256) { _, _ in (128, 128, 128) }
    let painted = snapbackPicture(256, 256) { x, _ in x < 128 ? (128, 128, 128) : (133, 133, 133) }
    var bytes = [UInt8](repeating: 0, count: 256 * 256 * 4)
    for y in 0..<256 { for x in 0..<128 { bytes[(y * 256 + x) * 4 + 3] = 255 } }
    let margins = CGImage(
      width: 256, height: 256, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 256 * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false,
      intent: .defaultIntent)!
    var inputs = GenerationInputs(image: grey)
    inputs.margins = margins
    let step = try #require(SnapbackStep.make(enabled: true, family: "ideogram_4.6", editModel: true, inputs: inputs))
    let result = snapbackBytes(step(painted))
    #expect(abs(result[128 * 256 + 220][0] - 133) <= 1)
    #expect(result[128 * 256 + 10][0] == 128)
  }

  @Test func anotherSizeLeavesTheResultAlone() throws {
    let small = snapbackPicture(64, 64) { _, _ in (0, 0, 0) }
    let step = try #require(
      SnapbackStep.make(
        enabled: true, family: "ideogram_4.6", editModel: true, inputs: GenerationInputs(image: small)))
    #expect(snapbackBytes(step(result)) == snapbackBytes(result))
  }
}
