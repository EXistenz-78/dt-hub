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

  @Test func nothingToDo() {
    let inputs = GenerationInputs(image: canvas)
    #expect(SnapbackStep.make(enabled: false, family: "ideogram_4", editModel: true, inputs: inputs) == nil)
    #expect(SnapbackStep.make(enabled: true, family: "flux2", editModel: true, inputs: inputs) == nil)
    #expect(SnapbackStep.make(enabled: true, family: "ideogram_4", editModel: false, inputs: inputs) == nil)
    #expect(SnapbackStep.make(enabled: true, family: "ideogram_4", editModel: true, inputs: .none) == nil)
  }

  @Test func theCanvasIsTheReference() throws {
    let step = try #require(
      SnapbackStep.make(enabled: true, family: "ideogram_4", editModel: true, inputs: GenerationInputs(image: canvas)))
    #expect(corner(step(result)) == corner(canvas))
  }

  @Test func withoutACanvasTheFirstMoodboardPictureOfTheSameSize() throws {
    let off = GenerationHint(imageData: png(snapbackPicture(256, 256) { _, _ in (0, 0, 0) }), weight: 0)
    let inputs = GenerationInputs(hints: [off, GenerationHint(imageData: png(canvas))])
    let step = try #require(SnapbackStep.make(enabled: true, family: "ideogram_4", editModel: true, inputs: inputs))
    #expect(corner(step(result)) == corner(canvas))
  }

  @Test func anotherSizeLeavesTheResultAlone() throws {
    let small = snapbackPicture(64, 64) { _, _ in (0, 0, 0) }
    let step = try #require(
      SnapbackStep.make(
        enabled: true, family: "ideogram_4", editModel: true, inputs: GenerationInputs(image: small)))
    #expect(snapbackBytes(step(result)) == snapbackBytes(result))
  }
}
