import CoreGraphics
import CoreML
import CoreVideo
import Foundation

/// The model on disk does not open (a failure of one run is something else, and does not condemn the files).
enum DPMoGeError: Error, Equatable {
  case cannotLoad
}

/// MoGe-3 as a Core ML model with one function per shape of picture (`landscape`, `portrait`, `square`). Only the function
/// last used is kept loaded, so there is one copy of the weights in memory. It runs on CPU and GPU: the Neural Engine
/// compiler can hang on this model.
struct CoreMLMoGeModel: DPGeometryModel {
  private final class Loaded: @unchecked Sendable {
    private let lock = NSLock()
    private var name = ""
    private var model: MLModel?

    func model(_ function: String, at url: URL) throws -> MLModel {
      try lock.withLock {
        if function == name, let model { return model }
        model = nil
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndGPU
        configuration.functionName = function
        guard let loaded = try? MLModel(contentsOf: url, configuration: configuration) else { throw DPMoGeError.cannotLoad }
        name = function
        model = loaded
        return loaded
      }
    }
  }

  private let compiledModel: URL
  private let loaded = Loaded()

  init(compiledModel: URL) {
    self.compiledModel = compiledModel
  }

  /// Whether the compiled model is all there. It is not opened: that would load 660 MB at every launch of the app just to
  /// say it exists. A model that is there and does not open is found at the first Create.
  static func looksCompiled(_ compiledModel: URL) -> Bool {
    ["coremldata.bin", "model.mil", "weights/weight.bin"].allSatisfy {
      FileManager.default.fileExists(atPath: compiledModel.appendingPathComponent($0).path)
    }
  }

  /// Wider than 1.15:1 is landscape, taller than 1:1.15 is portrait, the rest square.
  static func shape(width: Int, height: Int) -> (name: String, width: Int, height: Int) {
    let ratio = Double(width) / Double(max(1, height))
    if ratio > 1.15 { return ("landscape", 896, 672) }
    if ratio < 0.87 { return ("portrait", 672, 896) }
    return ("square", 784, 784)
  }

  func inputSize(forWidth width: Int, height: Int) -> (width: Int, height: Int) {
    let shape = Self.shape(width: width, height: height)
    return (shape.width, shape.height)
  }

  /// `image` has the size `inputSize` asked for; the picture's own proportions are inside it, so the function is chosen
  /// by the size of the canvas.
  func predict(_ image: CGImage) throws -> DPGeometry {
    let width = image.width, height = image.height
    let model = try loaded.model(Self.shape(width: width, height: height).name, at: compiledModel)
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(
      kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
      [kCVPixelBufferCGImageCompatibilityKey: true] as CFDictionary, &buffer)
    guard let buffer else { throw DPDepthError.cannotResize }
    CVPixelBufferLockBaseAddress(buffer, [])
    let context = CGContext(
      data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    CVPixelBufferUnlockBaseAddress(buffer, [])

    let features = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: buffer)])
    let result = try model.prediction(from: features)
    guard let normal = result.featureValue(for: "normal")?.imageBufferValue,
      let points = result.featureValue(for: "points")?.multiArrayValue,
      let mask = result.featureValue(for: "mask")?.multiArrayValue
    else { throw DPDepthError.noDepthOutput }
    return DPGeometry(
      normal: try Self.colour(normal), width: width, height: height,
      points: try Self.planes(points, count: 3, width: width, height: height),
      mask: try Self.planes(mask, count: 1, width: width, height: height))
  }

  /// A 1×C×H×W Float32 array as C planes one after the other, whatever the padding of its rows.
  static func planes(_ array: MLMultiArray, count: Int, width: Int, height: Int) throws -> [Float] {
    guard array.dataType == .float32, array.shape.map(\.intValue) == [1, count, height, width] else {
      throw DPDepthError.noDepthOutput
    }
    let strides = array.strides.map(\.intValue)
    var values = [Float](repeating: 0, count: count * width * height)
    array.withUnsafeBytes { raw in
      let source = raw.bindMemory(to: Float.self)
      for channel in 0..<count {
        for y in 0..<height {
          let row = channel * strides[1] + y * strides[2]
          for x in 0..<width { values[(channel * height + y) * width + x] = source[row + x * strides[3]] }
        }
      }
    }
    return values
  }

  /// A BGRA pixel buffer as an sRGB picture (copied: the buffer belongs to the model).
  static func colour(_ buffer: CVPixelBuffer) throws -> CGImage {
    guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else {
      throw DPDepthError.unsupportedOutput(CVPixelBufferGetPixelFormatType(buffer))
    }
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    guard let base = CVPixelBufferGetBaseAddress(buffer),
      let provider = CGDataProvider(data: Data(bytes: base, count: stride * height) as CFData),
      let image = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: stride,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { throw DPDepthError.noDepthOutput }
    return image
  }
}
