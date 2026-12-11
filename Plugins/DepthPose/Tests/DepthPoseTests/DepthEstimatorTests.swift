import CoreGraphics
import Foundation
import Testing

@testable import DepthPose

/// A model that records what it was asked and answers with a horizontal gradient inside the picture it was given, and
/// 255 in the padding the estimator added around it (so a test can see whether the padding was cropped out).
final class FakeDepthModel: DPDepthModel, @unchecked Sendable {
  private let lock = NSLock()
  private var _received: [(Int, Int)] = []
  var received: [(Int, Int)] { lock.withLock { _received } }
  let landscapeInput: (width: Int, height: Int)
  let portraitInput: (width: Int, height: Int)
  let outputSize: (Int, Int)?
  let low: UInt8
  let high: UInt8
  /// The content rectangle (in input pixels) outside which the answer is 255; nil = no padding marked.
  var content: DepthEstimator.Fit?
  var failure: (any Error)?
  var stretchesInput = false
  private var _input: CGImage?
  var lastInput: CGImage? { lock.withLock { _input } }

  init(
    landscapeInput: (width: Int, height: Int) = (1036, 784), portraitInput: (width: Int, height: Int) = (784, 1036),
    outputSize: (Int, Int)? = nil, low: UInt8 = 10, high: UInt8 = 40
  ) {
    self.landscapeInput = landscapeInput
    self.portraitInput = portraitInput
    self.outputSize = outputSize
    self.low = low
    self.high = high
  }

  func inputSize(forWidth width: Int, height: Int) -> (width: Int, height: Int) {
    width >= height ? landscapeInput : portraitInput
  }

  func predict(_ image: CGImage) throws -> CGImage {
    lock.withLock {
      _received.append((image.width, image.height))
      _input = image
    }
    if let failure { throw failure }
    let (w, h) = outputSize ?? (image.width, image.height)
    var bytes = [UInt8](repeating: 255, count: w * h)
    let sx = Double(w) / Double(image.width), sy = Double(h) / Double(image.height)
    let box = content ?? DepthEstimator.Fit(width: image.width, height: image.height, x: 0, y: 0)
    let x0 = Int((Double(box.x) * sx).rounded()), x1 = Int((Double(box.x + box.width) * sx).rounded())
    let y0 = Int((Double(box.y) * sy).rounded()), y1 = Int((Double(box.y + box.height) * sy).rounded())
    for y in y0..<min(h, y1) {
      for x in x0..<min(w, x1) {
        let t = x1 - x0 <= 1 ? 0 : Double(x - x0) / Double(x1 - x0 - 1)
        bytes[y * w + x] = UInt8(Double(low) + Double(high - low) * t)
      }
    }
    return Pictures.gray(bytes, width: w, height: h)
  }
}

extension Pictures {
  static func pixels(_ image: CGImage) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height)
    bytes.withUnsafeMutableBytes { buffer in
      let context = CGContext(
        data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return bytes
  }

  static func gray(_ bytes: [UInt8], width: Int, height: Int) -> CGImage {
    CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
      provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)!
  }
}

struct Boom: Error {}

@Suite("DepthEstimator")
struct DepthEstimatorTests {
  /// Depth Anything 3 reads black borders as very near things: its input is the picture stretched to the whole canvas.
  @Test func aModelThatStretchesGetsNoBordersAndGivesTheMapBackAtThePicturesSize() throws {
    let model = FakeDepthModel(landscapeInput: (896, 896))
    model.stretchesInput = true
    let white = Pictures.gray([UInt8](repeating: 220, count: 200 * 100), width: 200, height: 100)
    let map = try DepthEstimator(model: model).depthMap(for: white)
    let input = try #require(model.lastInput)
    #expect(input.width == 896 && input.height == 896)
    let pixels = Pictures.pixels(input)
    for corner in [(2, 2), (893, 2), (2, 893), (893, 893)] {
      #expect(pixels[corner.1 * 896 + corner.0] > 150, "no black border at \(corner)")
    }
    #expect(map.width == 200 && map.height == 100)
    let out = Pictures.pixels(map)
    #expect(out[50 * 200] < 10 && out[50 * 200 + 199] > 245, "the whole answer, edge to edge")
  }

  @Test func theShapeNearestToThePictureIsTheOneUsed() {
    let cases: [(Int, Int, String)] = [
      (1000, 1000, "square"), (1100, 1000, "square"), (1536, 1024, "landscape"), (1024, 768, "landscape"),
      (768, 1024, "portrait"), (1024, 1536, "portrait"), (1920, 1080, "wide"), (3000, 1000, "wide"),
      (1080, 1920, "tall"), (500, 2000, "tall"),
    ]
    for (width, height, name) in cases {
      #expect(CoreMLDepthModel.shape(forWidth: width, height: height).name == name, "\(width)x\(height)")
    }
    #expect(CoreMLDepthModel.shapes.map { "\($0.name) \($0.width)x\($0.height)" } == [
      "square 896x896", "landscape 1036x784", "portrait 784x1036", "wide 1036x588", "tall 588x1036",
    ])
  }

  @Test func onlyTheModelOfBeforeHasBordersAroundThePicture() {
    let folder = URL(fileURLWithPath: "/models")
    #expect(CoreMLDepthModel.padsInput(folder.appendingPathComponent("DepthAnythingV2BaseF16.mlmodelc")))
    #expect(!CoreMLDepthModel.padsInput(folder.appendingPathComponent("DepthAnything3MonoLargeF16.mlmodelc")))
  }

  @Test func aPictureIsFittedInsideTheModelInputKeepingItsProportions() {
    let input = (width: 518, height: 392)
    #expect(DepthEstimator.fit(width: 800, height: 600, into: input) == .init(width: 518, height: 389, x: 0, y: 1))
    #expect(DepthEstimator.fit(width: 768, height: 1024, into: input) == .init(width: 294, height: 392, x: 112, y: 0))
    #expect(DepthEstimator.fit(width: 500, height: 500, into: input) == .init(width: 392, height: 392, x: 63, y: 0))
  }

  @Test func anExtremeShapeStillGetsAtLeastOnePixel() {
    let wide = DepthEstimator.fit(width: 10000, height: 100, into: (width: 518, height: 392))
    #expect(wide.width == 518 && wide.height == 5 && wide.y == 193)
    let tall = DepthEstimator.fit(width: 100, height: 10000, into: (width: 518, height: 392))
    #expect(tall.height == 392 && tall.width == 4)
  }

  @Test func theModelGetsExactlyItsInputSize() throws {
    let model = FakeDepthModel()
    _ = try DepthEstimator(model: model).depthMap(for: Pictures.image(width: 200, height: 100))
    #expect(model.received.count == 1 && model.received[0] == (1036, 784))
  }

  @Test func aPortraitPictureGoesToThePortraitInput() throws {
    let model = FakeDepthModel()
    _ = try DepthEstimator(model: model).depthMap(for: Pictures.image(width: 100, height: 300))
    _ = try DepthEstimator(model: model).depthMap(for: Pictures.image(width: 100, height: 100))  // square: landscape
    #expect(model.received.count == 2 && model.received[0] == (784, 1036) && model.received[1] == (1036, 784))
  }

  @Test func theOutputGoesBackToTheSizeOfTheImage() throws {
    let map = try DepthEstimator(model: FakeDepthModel()).depthMap(for: Pictures.image(width: 200, height: 100))
    #expect(map.width == 200 && map.height == 100)
  }

  @Test func aHugeImageIsReducedBeforeTheModel() throws {
    let map = try DepthEstimator(model: FakeDepthModel()).depthMap(for: Pictures.image(width: 3000, height: 1500))
    #expect(map.width == 2048 && map.height == 1024)
  }

  @Test func thePaddingIsCroppedOutOfTheAnswer() throws {
    // A portrait picture leaves bands at the sides of the model input; the fake paints them 255.
    let model = FakeDepthModel()
    model.content = DepthEstimator.fit(width: 100, height: 200, into: model.portraitInput)
    let map = try DepthEstimator(model: model).depthMap(for: Pictures.image(width: 100, height: 200))
    #expect(map.width == 100 && map.height == 200)
    #expect(Pictures.pixel(map, 0, 100)[0] <= 6)  // the left edge of the content, not the white band
    #expect(Pictures.pixel(map, 99, 100)[0] >= 250)
  }

  @Test func theOutputIsNormalisedFrom0To255() throws {
    let map = try DepthEstimator(model: FakeDepthModel(low: 10, high: 40)).depthMap(
      for: Pictures.image(width: 100, height: 20))
    #expect(Pictures.pixel(map, 0, 10)[0] <= 6)
    #expect(Pictures.pixel(map, 99, 10)[0] >= 250)
  }

  @Test func theHighestModelValueIsTheNearestAndTheBrightest() throws {
    let map = try DepthEstimator(model: FakeDepthModel()).depthMap(for: Pictures.image(width: 100, height: 20))
    #expect(Pictures.pixel(map, 90, 10)[0] > Pictures.pixel(map, 10, 10)[0])
  }

  @Test func invertingFlipsNearAndFar() throws {
    let map = try DepthEstimator(model: FakeDepthModel(), invertsModelOutput: true).depthMap(
      for: Pictures.image(width: 100, height: 20))
    #expect(Pictures.pixel(map, 0, 10)[0] >= 250)
    #expect(Pictures.pixel(map, 99, 10)[0] <= 6)
  }

  @Test func aFlatOutputDoesNotDivideByZero() throws {
    let map = try DepthEstimator(model: FakeDepthModel(low: 77, high: 77)).depthMap(
      for: Pictures.image(width: 40, height: 40))
    let values = Set((0..<40).map { Pictures.pixel(map, $0, 20)[0] })
    #expect(values.count == 1)
  }

  @Test func aFailingModelThrows() {
    let model = FakeDepthModel()
    model.failure = Boom()
    #expect(throws: Boom.self) { try DepthEstimator(model: model).depthMap(for: Pictures.image(width: 40, height: 40)) }
  }
}
