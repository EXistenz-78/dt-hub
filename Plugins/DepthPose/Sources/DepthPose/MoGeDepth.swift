import CoreGraphics
import Foundation

/// The grey depth map from MoGe's point map, near is bright (as Depth Anything's).
///
/// MoGe gives the points up to a shift along z. The shift is the one that makes the points project back onto their own
/// pixels (`solve_optimal_focal_shift` of the official code): one unknown, with the focal length in closed form. The map is
/// then 1/(z + shift), stretched between its 0.2 and 99.8 percentiles and multiplied by the mask, so what the model does not
/// vouch for (a sky, a plain backdrop) fades to black instead of ending in a ragged edge.
enum MoGeDepth {
  /// `points`: planes x, y, z of `width`×`height`; `mask` 0…1. The view plane has the proportions of that rectangle.
  static func shift(points: [Float], mask: [Float], width: Int, height: Int) -> (shift: Float, focal: Float) {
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
    guard samples.count >= 2 else { return (0, 1) }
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
    return (Float(s), Float(best.focal))
  }

  static func map(points: [Float], mask: [Float], width: Int, height: Int) -> CGImage {
    let count = width * height
    let shift = shift(points: points, mask: mask, width: width, height: height).shift
    var disparity = [Float](repeating: 0, count: count)
    var valid: [Float] = []
    valid.reserveCapacity(count)
    for i in 0..<count {
      let z = points[2 * count + i] + shift
      guard z.isFinite, z > 1e-6 else { continue }
      disparity[i] = 1 / z
      if mask[i] > 0.5 { valid.append(disparity[i]) }
    }
    var bytes = [UInt8](repeating: 0, count: count)
    if !valid.isEmpty {
      valid.sort()
      let low = valid[Int(Double(valid.count - 1) * 0.002)], high = valid[Int(Double(valid.count - 1) * 0.998)]
      for i in 0..<count where disparity[i] > 0 {
        // A scene all at one distance has no range: mid grey.
        let value = high > low ? max(0, min(1, (disparity[i] - low) / (high - low))) : 0.5
        bytes[i] = UInt8((value * max(0, min(1, mask[i])) * 255).rounded())
      }
    }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
      provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)!
  }

  /// A grey picture at another size, smoothly.
  static func resizedGrey(_ image: CGImage, width: Int, height: Int) -> CGImage? {
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()
  }
}
