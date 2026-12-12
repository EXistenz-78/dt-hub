import CoreGraphics
import CoreML
import CoreVideo
import Foundation

/// The nearness map from MoGe's point map, in the same terms as Depth Anything's (about 1/distance, stretched to 0…1 for
/// each picture), with what the model does not vouch for (a sky, a plain backdrop) at 0, the far end.
///
/// MoGe gives the points up to a shift along z. The shift is the one that makes the points project back onto their own
/// pixels (`solve_optimal_focal_shift` of the official code): one unknown, with the focal length in closed form. The map is
/// then 1/(z + shift), stretched between its 0.2 and 99.8 percentiles and multiplied by the mask.
enum RFMoGeDepth {
  /// `points`: planes x, y, z of `width`×`height`; `mask` 0…1.
  static func shift(points: [Float], mask: [Float], width: Int, height: Int) -> Float {
    let count = width * height
    let aspect = Double(width) / Double(height)
    let spanX = aspect / (1 + aspect * aspect).squareRoot() * Double(width - 1) / Double(width)
    let spanY = 1 / (1 + aspect * aspect).squareRoot() * Double(height - 1) / Double(height)
    var samples: [(x: Double, y: Double, z: Double, u: Double, v: Double)] = []
    let grid = 64
    for row in 0..<grid {
      let y = row * height / grid
      let v = spanY * (height > 1 ? 2 * Double(y) / Double(height - 1) - 1 : 0)
      for column in 0..<grid {
        let x = column * width / grid
        let i = y * width + x
        let z = Double(points[2 * count + i])
        guard mask[i] > 0.5, z.isFinite, z > 0 else { continue }
        let u = spanX * (width > 1 ? 2 * Double(x) / Double(width - 1) - 1 : 0)
        samples.append((Double(points[i]), Double(points[count + i]), z, u, v))
      }
    }
    guard samples.count >= 2 else { return 0 }
    let floor = -samples.map(\.z).min()!

    /// The focal that fits best for a shift, and the squared error left.
    func fit(_ s: Double) -> (focal: Double, residuals: [Double], cost: Double) {
      var top = 0.0, bottom = 0.0
      for p in samples {
        let px = p.x / (p.z + s), py = p.y / (p.z + s)
        top += px * p.u + py * p.v
        bottom += px * px + py * py
      }
      let focal = bottom > 0 ? top / bottom : 1
      var residuals: [Double] = []
      residuals.reserveCapacity(samples.count * 2)
      for p in samples {
        residuals.append(focal * p.x / (p.z + s) - p.u)
        residuals.append(focal * p.y / (p.z + s) - p.v)
      }
      return (focal, residuals, residuals.reduce(0) { $0 + $1 * $1 })
    }

    var s = 0.0
    var best = fit(s)
    var damping = 1e-3
    for _ in 0..<60 {
      let step = 1e-6 * max(1, abs(s))
      let near = fit(s + step)
      var gradient = 0.0, curvature = 0.0
      for (a, b) in zip(near.residuals, best.residuals) {
        let slope = (a - b) / step
        gradient += slope * b
        curvature += slope * slope
      }
      guard curvature > 0 else { break }
      let move = -gradient / (curvature * (1 + damping))
      // Every sample stays in front of the camera.
      let candidate = max(s + move, floor + (s - floor) * 0.1)
      let tried = fit(candidate)
      if tried.cost < best.cost {
        let small = abs(candidate - s) < 1e-7
        s = candidate
        best = tried
        damping *= 0.3
        if small { break }
      } else {
        damping *= 10
        if damping > 1e6 { break }
      }
    }
    return Float(s)
  }

  static func nearness(points: [Float], mask: [Float], width: Int, height: Int) -> [Float] {
    let count = width * height
    guard count > 0, points.count == 3 * count, mask.count == count else { return [Float](repeating: 0, count: max(count, 0)) }
    let shift = shift(points: points, mask: mask, width: width, height: height)
    var disparity = [Float](repeating: 0, count: count)
    var valid: [Float] = []
    valid.reserveCapacity(count)
    for i in 0..<count {
      let z = points[2 * count + i] + shift
      guard z.isFinite, z > 1e-6 else { continue }
      disparity[i] = 1 / z
      if mask[i] > 0.5 { valid.append(disparity[i]) }
    }
    var near = [Float](repeating: 0, count: count)
    guard !valid.isEmpty else { return near }
    valid.sort()
    let low = valid[Int(Double(valid.count - 1) * 0.002)], high = valid[Int(Double(valid.count - 1) * 0.998)]
    for i in 0..<count where disparity[i] > 0 {
      // A scene all at one distance has no range: mid.
      let value = high > low ? max(0, min(1, (disparity[i] - low) / (high - low))) : 0.5
      near[i] = value * max(0, min(1, mask[i]))
    }
    return near
  }
}

/// Where the picture goes on the model's canvas.
struct RFFit: Equatable, Sendable {
  var width: Int
  var height: Int
  var x: Int
  var y: Int
}

/// MoGe-3 as a Core ML model with one function per shape of picture. The picture is fitted inside the canvas of the nearest
/// shape without being deformed (the empty part is black, and the answer for it is thrown away). It runs on CPU and GPU: the
/// Neural Engine compiler can hang on this model.
struct RFMoGeEstimator: Sendable {
  let modelURL: URL

  /// Wider than 1.15:1 is landscape, taller than 1:1.15 is portrait, the rest square.
  static func shape(forWidth width: Int, height: Int) -> RFDepthShape {
    let ratio = Double(width) / Double(max(1, height))
    if ratio > 1.15 { return RFDepthShape(name: "landscape", width: 966, height: 728) }
    if ratio < 0.87 { return RFDepthShape(name: "portrait", width: 728, height: 966) }
    return RFDepthShape(name: "square", width: 840, height: 840)
  }

  static func fit(width: Int, height: Int, into shape: RFDepthShape) -> RFFit {
    let scale = min(Double(shape.width) / Double(width), Double(shape.height) / Double(height))
    let fitWidth = min(shape.width, max(1, Int((Double(width) * scale).rounded())))
    let fitHeight = min(shape.height, max(1, Int((Double(height) * scale).rounded())))
    return RFFit(width: fitWidth, height: fitHeight, x: (shape.width - fitWidth) / 2, y: (shape.height - fitHeight) / 2)
  }

  /// Whether the compiled model is all there. It is not opened: that would load 660 MB just to say it exists.
  static func looksCompiled(_ compiledModel: URL) -> Bool {
    ["coremldata.bin", "model.mil", "weights/weight.bin"].allSatisfy {
      FileManager.default.fileExists(atPath: compiledModel.appendingPathComponent($0).path)
    }
  }

  func estimate(_ image: CGImage) async throws -> RFDepthMap {
    let modelURL = modelURL
    return try await Task.detached(priority: .userInitiated) {
      let shape = Self.shape(forWidth: image.width, height: image.height)
      let place = Self.fit(width: image.width, height: image.height, into: shape)
      guard let padded = Self.padded(image, into: shape, at: place) else { throw RFDepthError.cannotResize }
      let buffer = try Self.pixelBuffer(of: padded)
      let configuration = MLModelConfiguration()
      configuration.computeUnits = .cpuAndGPU
      configuration.functionName = shape.name
      let model = try MLModel(contentsOf: modelURL, configuration: configuration)
      let features = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: buffer)])
      let result = try model.prediction(from: features)
      guard let pointsArray = result.featureValue(for: "points")?.multiArrayValue,
        let maskArray = result.featureValue(for: "mask")?.multiArrayValue
      else { throw RFDepthError.noDepthOutput }
      let all = try Self.planes(pointsArray, count: 3, width: shape.width, height: shape.height)
      let allMask = try Self.planes(maskArray, count: 1, width: shape.width, height: shape.height)
      // The picture's own part only: the padding would spoil both the shift and the stretch.
      let count = place.width * place.height
      var points = [Float](repeating: 0, count: 3 * count)
      var mask = [Float](repeating: 0, count: count)
      for y in 0..<place.height {
        for x in 0..<place.width {
          let to = y * place.width + x, from = (y + place.y) * shape.width + (x + place.x)
          mask[to] = allMask[from]
          for channel in 0..<3 { points[channel * count + to] = all[channel * shape.width * shape.height + from] }
        }
      }
      let near = RFMoGeDepth.nearness(points: points, mask: mask, width: place.width, height: place.height)
      return RFImage.resample(
        RFDepthMap(width: place.width, height: place.height, near: near), toWidth: image.width, height: image.height)
    }.value
  }

  /// The picture on a black canvas of the model's size, at `place`.
  static func padded(_ image: CGImage, into shape: RFDepthShape, at place: RFFit) -> CGImage? {
    guard
      let context = CGContext(
        data: nil, width: shape.width, height: shape.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: shape.width, height: shape.height))
    context.interpolationQuality = .high
    context.draw(
      image, in: CGRect(x: place.x, y: shape.height - place.y - place.height, width: place.width, height: place.height))
    return context.makeImage()
  }

  private static func pixelBuffer(of image: CGImage) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(
      kCFAllocatorDefault, image.width, image.height, kCVPixelFormatType_32BGRA,
      [kCVPixelBufferCGImageCompatibilityKey: true] as CFDictionary, &buffer)
    guard let buffer else { throw RFDepthError.cannotResize }
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard
      let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer), width: image.width, height: image.height, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { throw RFDepthError.cannotResize }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return buffer
  }

  /// A 1×C×H×W Float32 array as C planes one after the other, whatever the padding of its rows.
  static func planes(_ array: MLMultiArray, count: Int, width: Int, height: Int) throws -> [Float] {
    guard array.dataType == .float32, array.shape.map(\.intValue) == [1, count, height, width] else {
      throw RFDepthError.noDepthOutput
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
}
