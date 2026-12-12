import CoreGraphics
import CoreML
import CoreVideo
import Foundation

/// A depth map as the model gives it: nearness (about 1/distance, stretched to 0…1 for each picture, the sky near 0),
/// row by row. Not stretched to 8 bits: the blur needs the real values.
struct RFDepthMap: Sendable {
  let width: Int
  let height: Int
  var near: [Float]
}

extension RFDepthMap {
  /// Nearness on a logarithmic scale, `log(1 + k·n) / log(1 + k)`, which keeps 0 and 1, keeps the order and opens up the
  /// far end. Depth Anything's nearness is about 1/distance, so a whole background from a path to the horizon is squeezed
  /// into the first tenth of the scale, where the blur cannot tell its planes apart; on this scale they are spread out.
  func logStretched(strength k: Float) -> RFDepthMap {
    guard k > 0 else { return self }
    let scale = 1 / log(1 + k)
    var out = self
    out.near = near.map { min(max(log(1 + k * min(max($0, 0), 1)) * scale, 0), 1) }
    return out
  }
}

extension RFDepthSource {
  /// How much the model's nearness is stretched at the far end before it is used (see `logStretched`). MoGe's already
  /// has its planes apart.
  var logStrength: Float { self == .depthAnything ? 30 : 0 }
}

struct RFDepthShape: Equatable, Sendable {
  var name: String
  var width: Int
  var height: Int
}

enum RFDepthError: Error, Equatable {
  case cannotResize
  case noDepthOutput
  case unsupportedOutput(UInt32)
}

/// Depth Anything 3 as a Core ML model with one function per picture shape, each taking one fixed size; the picture is
/// stretched to the nearest shape (black borders would make the model see very near things where they are).
struct RFDepthEstimator: Sendable {
  /// The shapes of Depth Anything 3, as Depth & Pose's converter makes them.
  static let shapes = [
    RFDepthShape(name: "square", width: 896, height: 896), RFDepthShape(name: "landscape", width: 1036, height: 784),
    RFDepthShape(name: "portrait", width: 784, height: 1036), RFDepthShape(name: "wide", width: 1036, height: 588),
    RFDepthShape(name: "tall", width: 588, height: 1036),
  ]

  let modelURL: URL

  /// The shape whose proportions are nearest to the picture's: the least stretching.
  static func shape(forWidth width: Int, height: Int) -> RFDepthShape {
    let ratio = Double(width) / Double(max(1, height))
    func distance(_ shape: RFDepthShape) -> Double { abs(log(ratio / (Double(shape.width) / Double(shape.height)))) }
    return shapes.min { distance($0) < distance($1) }!
  }

  /// Half floats of a one-component buffer as floats, as they are.
  static func floats(fromHalf buffer: CVPixelBuffer) throws -> RFDepthMap {
    let format = CVPixelBufferGetPixelFormatType(buffer)
    guard format == kCVPixelFormatType_OneComponent16Half else { throw RFDepthError.unsupportedOutput(format) }
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw RFDepthError.noDepthOutput }
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    var values = [Float](repeating: 0, count: width * height)
    for y in 0..<height {
      let row = base.advanced(by: y * stride).assumingMemoryBound(to: Float16.self)
      for x in 0..<width { values[y * width + x] = Float(row[x]) }
    }
    return RFDepthMap(width: width, height: height, near: values)
  }

  func estimate(_ image: CGImage) async throws -> RFDepthMap {
    let modelURL = modelURL
    return try await Task.detached(priority: .userInitiated) {
      let shape = Self.shape(forWidth: image.width, height: image.height)
      let buffer = try Self.pixelBuffer(of: image, width: shape.width, height: shape.height)
      let configuration = MLModelConfiguration()
      configuration.computeUnits = .cpuAndGPU  // on the Neural Engine it is two to three times slower
      configuration.functionName = shape.name
      let model = try MLModel(contentsOf: modelURL, configuration: configuration)
      let features = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: buffer)])
      let result = try model.prediction(from: features)
      guard let depth = result.featureValue(for: "depth")?.imageBufferValue else { throw RFDepthError.noDepthOutput }
      return try Self.floats(fromHalf: depth)
    }.value
  }

  private static func pixelBuffer(of image: CGImage, width: Int, height: Int) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(
      kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
      [kCVPixelBufferCGImageCompatibilityKey: true] as CFDictionary, &buffer)
    guard let buffer else { throw RFDepthError.cannotResize }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard
      let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { throw RFDepthError.cannotResize }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return buffer
  }
}
