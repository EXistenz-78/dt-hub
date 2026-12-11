import CoreGraphics
import CoreML
import CoreVideo

/// Depth Anything as a Core ML model with one function per picture shape, each taking one fixed size. The input is called
/// `image`, the output `depth`.
///
/// Depth Anything 3 has five shapes and takes the picture stretched to the nearest one: black borders make it see very
/// near things where they are. The V2 model of 1.2, used until the new one is downloaded, has two (`landscape` and
/// `portrait`) and takes the picture inside them with borders.
struct CoreMLDepthModel: DPDepthModel, @unchecked Sendable {
  struct Shape: Equatable, Sendable {
    var name: String
    var width: Int
    var height: Int
  }

  /// The shapes of Depth Anything 3, as `Scripts/convert_depth_model.py` makes them.
  static let shapes = [
    Shape(name: "square", width: 896, height: 896), Shape(name: "landscape", width: 1036, height: 784),
    Shape(name: "portrait", width: 784, height: 1036), Shape(name: "wide", width: 1036, height: 588),
    Shape(name: "tall", width: 588, height: 1036),
  ]

  /// The shape whose proportions are nearest to the picture's: the least stretching.
  static func shape(forWidth width: Int, height: Int) -> Shape {
    let ratio = Double(width) / Double(max(1, height))
    func distance(_ shape: Shape) -> Double { abs(log(ratio / (Double(shape.width) / Double(shape.height)))) }
    return shapes.min { distance($0) < distance($1) }!
  }

  static func padsInput(_ compiledModel: URL) -> Bool { compiledModel.lastPathComponent.hasPrefix("DepthAnythingV2") }

  private let compiledModel: URL
  /// The two functions of the V2 model; nil with Depth Anything 3, which loads only the shape each picture needs.
  private let previous: (landscape: MLModel, portrait: MLModel)?

  var stretchesInput: Bool { previous == nil }

  init(compiledModel: URL) throws {
    self.compiledModel = compiledModel
    guard Self.padsInput(compiledModel) else {
      previous = nil
      return
    }
    previous = (try Self.load(compiledModel, "landscape"), try Self.load(compiledModel, "portrait"))
  }

  private static func load(_ compiledModel: URL, _ function: String) throws -> MLModel {
    let configuration = MLModelConfiguration()
    configuration.computeUnits = .cpuAndGPU  // on the Neural Engine it is two to three times slower
    configuration.functionName = function
    return try MLModel(contentsOf: compiledModel, configuration: configuration)
  }

  private func model(forWidth width: Int, height: Int) throws -> MLModel {
    guard let previous else { return try Self.load(compiledModel, Self.shape(forWidth: width, height: height).name) }
    return width >= height ? previous.landscape : previous.portrait
  }

  func inputSize(forWidth width: Int, height: Int) -> (width: Int, height: Int) {
    guard let previous else {
      let shape = Self.shape(forWidth: width, height: height)
      return (shape.width, shape.height)
    }
    let model = width >= height ? previous.landscape : previous.portrait
    let constraint = model.modelDescription.inputDescriptionsByName["image"]?.imageConstraint
    return (constraint?.pixelsWide ?? 1036, constraint?.pixelsHigh ?? 784)
  }

  func predict(_ image: CGImage) throws -> CGImage {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(
      kCFAllocatorDefault, image.width, image.height, kCVPixelFormatType_32BGRA,
      [kCVPixelBufferCGImageCompatibilityKey: true] as CFDictionary, &buffer)
    guard let buffer else { throw DPDepthError.cannotResize }
    CVPixelBufferLockBaseAddress(buffer, [])
    let context = CGContext(
      data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    CVPixelBufferUnlockBaseAddress(buffer, [])

    let features = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: buffer)])
    let result = try model(forWidth: image.width, height: image.height).prediction(from: features)
    guard let depth = result.featureValue(for: "depth")?.imageBufferValue else { throw DPDepthError.noDepthOutput }
    return try Self.grey(depth)
  }

  /// A grey pixel buffer (8-bit, or half floats stretched to 8 bits) as a picture.
  static func grey(_ buffer: CVPixelBuffer) throws -> CGImage {
    let format = CVPixelBufferGetPixelFormatType(buffer)
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw DPDepthError.noDepthOutput }
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    var bytes = [UInt8](repeating: 0, count: width * height)
    switch format {
    case kCVPixelFormatType_OneComponent8:
      for y in 0..<height {
        let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
        for x in 0..<width { bytes[y * width + x] = row[x] }
      }
    case kCVPixelFormatType_OneComponent16Half:
      var values = [Float](repeating: 0, count: width * height)
      for y in 0..<height {
        let row = base.advanced(by: y * stride).assumingMemoryBound(to: Float16.self)
        for x in 0..<width { values[y * width + x] = Float(row[x]) }
      }
      let low = values.min() ?? 0, high = values.max() ?? 1
      let range = max(high - low, .leastNormalMagnitude)
      for i in values.indices { bytes[i] = UInt8(max(0, min(255, ((values[i] - low) / range * 255).rounded()))) }
    default:
      throw DPDepthError.unsupportedOutput(format)
    }
    guard
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
        provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true,
        intent: .defaultIntent)
    else { throw DPDepthError.noDepthOutput }
    return image
  }
}
