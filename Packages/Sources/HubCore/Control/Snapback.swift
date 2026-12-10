import Accelerate
import CoreGraphics
import Foundation

/// Puts back, from the reference, the pixels an edit did not change: Ideogram 4.6 repaints the whole
/// picture, and the small drift adds up when a result becomes the next source. A port of
/// `diff_snapback` (ideogram-oss/ideogram4.6, snapback.py), with its values.
public enum Snapback {
  /// `mask` is like `GenerationInputs.mask`: transparent where the picture was to be regenerated, which
  /// counts as changed. Nil when `reference` is not the size of `output`.
  public static func apply(
    output: CGImage, reference: CGImage, mask: CGImage? = nil, changeThreshold: Float = 15,
    blurSigma: Float = 8, feather: Float = 60, shadeMatch: Bool = true
  ) -> CGImage? {
    let width = output.width
    let height = output.height
    guard width > 0, height > 0, reference.width == width, reference.height == height,
      var out = pixels(output), let ref = pixels(reference)
    else { return nil }
    let count = width * height

    var difference = [Float](repeating: 0, count: count)
    for i in 0..<count {
      var sum: Int = 0
      for c in 0..<3 { sum += abs(Int(out[i * 4 + c]) - Int(ref[i * 4 + c])) }
      difference[i] = Float(sum) / 3
    }
    if blurSigma > 0 { difference = blurred(difference, width: width, height: height, sigma: blurSigma) }

    var core = difference.map { $0 >= changeThreshold }
    if let mask, let alpha = alpha(of: mask, width: width, height: height) {
      for i in 0..<count where alpha[i] < 128 { core[i] = true }
    }

    // How much of the output each pixel keeps: 1 where it changed, fading to 0 within `feather`.
    var keep = [Float](repeating: 0, count: count)
    var distance = [Float]()
    if feather > 0 {
      distance = distanceTo(core, width: width, height: height)
      for i in 0..<count {
        let a = min(max(1 - distance[i] / feather, 0), 1)
        keep[i] = a * a * (3 - 2 * a)
      }
    } else {
      for i in 0..<count where core[i] { keep[i] = 1 }
    }

    // The colour of the output is brought to the reference's along the ring around what changed.
    if shadeMatch && feather > 0 && core.contains(true) {
      var shift = (l: 0.0, a: 0.0, b: 0.0)
      var ring = 0
      for i in 0..<count where !core[i] && distance[i] <= feather {
        let o = lab(out, i)
        let r = lab(ref, i)
        shift.l += Double(r.0 - o.0)
        shift.a += Double(r.1 - o.1)
        shift.b += Double(r.2 - o.2)
        ring += 1
      }
      if ring > 50 {
        let n = Double(ring)
        let mean = (Float(shift.l / n), Float(shift.a / n), Float(shift.b / n))
        // Only the pixels that keep some of the output need converting back.
        for i in 0..<count where keep[i] > 0 {
          let o = lab(out, i)
          let rgb = srgb(o.0 + mean.0, o.1 + mean.1, o.2 + mean.2)
          out[i * 4] = rgb.0
          out[i * 4 + 1] = rgb.1
          out[i * 4 + 2] = rgb.2
        }
      }
    }

    var result = ref
    for i in 0..<count where keep[i] > 0 {
      let a = keep[i]
      for c in 0..<3 {
        let value = Float(ref[i * 4 + c]) * (1 - a) + Float(out[i * 4 + c]) * a
        result[i * 4 + c] = UInt8(min(max(value, 0), 255))
      }
    }
    guard let provider = CGDataProvider(data: Data(result) as CFData) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  private static var sRGB: CGColorSpace { CGColorSpace(name: CGColorSpace.sRGB)! }

  /// RGBX bytes, top row first.
  private static func pixels(_ image: CGImage) -> [UInt8]? {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
          bytesPerRow: image.width * 4, space: sRGB,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
      return true
    }
    return drawn ? bytes : nil
  }

  private static func alpha(of image: CGImage, width: Int, height: Int) -> [UInt8]? {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.interpolationQuality = .none
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn ? (0..<(width * height)).map { bytes[$0 * 4 + 3] } : nil
  }

  /// A Gaussian blur, rows then columns, mirrored at the edges as OpenCV does.
  private static func blurred(_ plane: [Float], width: Int, height: Int, sigma: Float) -> [Float] {
    let radius = max(1, Int((sigma * 4).rounded()))
    var kernel = (-radius...radius).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
    let total = kernel.reduce(0, +)
    kernel = kernel.map { $0 / total }

    func mirrored(_ i: Int, _ n: Int) -> Int {
      guard n > 1 else { return 0 }
      let period = 2 * (n - 1)
      let k = ((i % period) + period) % period
      return k < n ? k : period - k
    }
    func rows(_ source: [Float], width: Int, height: Int) -> [Float] {
      var result = [Float](repeating: 0, count: source.count)
      var line = [Float](repeating: 0, count: width + 2 * radius)
      for y in 0..<height {
        for x in -radius..<(width + radius) { line[x + radius] = source[y * width + mirrored(x, width)] }
        result.withUnsafeMutableBufferPointer { buffer in
          vDSP_conv(line, 1, kernel, 1, buffer.baseAddress! + y * width, 1, vDSP_Length(width), vDSP_Length(kernel.count))
        }
      }
      return result
    }
    func transposed(_ source: [Float], width: Int, height: Int) -> [Float] {
      var result = [Float](repeating: 0, count: source.count)
      vDSP_mtrans(source, 1, &result, 1, vDSP_Length(width), vDSP_Length(height))
      return result
    }
    let horizontal = rows(plane, width: width, height: height)
    let vertical = rows(transposed(horizontal, width: width, height: height), width: height, height: width)
    return transposed(vertical, width: height, height: width)
  }

  /// Each pixel's Euclidean distance to the nearest marked one (Felzenszwalb and Huttenlocher).
  private static func distanceTo(_ marked: [Bool], width: Int, height: Int) -> [Float] {
    let far: Float = 1e12
    var squared = marked.map { $0 ? Float(0) : far }
    let longest = max(width, height)
    var line = [Float](repeating: 0, count: longest)
    var parabola = [Int](repeating: 0, count: longest)
    var boundary = [Float](repeating: 0, count: longest + 1)

    func pass(start: Int, step: Int, count: Int) {
      for i in 0..<count { line[i] = squared[start + i * step] }
      var k = 0
      parabola[0] = 0
      boundary[0] = -.infinity
      boundary[1] = .infinity
      for q in 1..<max(count, 1) {
        var s: Float
        repeat {
          let p = parabola[k]
          s = ((line[q] + Float(q * q)) - (line[p] + Float(p * p))) / Float(2 * q - 2 * p)
          if s > boundary[k] { break }
          k -= 1
        } while k >= 0
        k += 1
        parabola[k] = q
        boundary[k] = s
        boundary[k + 1] = .infinity
      }
      k = 0
      for q in 0..<count {
        while boundary[k + 1] < Float(q) { k += 1 }
        let p = parabola[k]
        squared[start + q * step] = Float((q - p) * (q - p)) + line[p]
      }
    }
    for x in 0..<width { pass(start: x, step: width, count: height) }
    for y in 0..<height { pass(start: y * width, step: 1, count: width) }
    return squared.map { $0.squareRoot() }
  }

  // CIE Lab (D65) of an sRGB pixel, as OpenCV computes it for float pictures.
  private static let linear: [Float] = (0..<256).map { value in
    let v = Float(value) / 255
    return v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
  }

  private static func lab(_ pixels: [UInt8], _ i: Int) -> (Float, Float, Float) {
    let r = linear[Int(pixels[i * 4])]
    let g = linear[Int(pixels[i * 4 + 1])]
    let b = linear[Int(pixels[i * 4 + 2])]
    let x = (0.412453 * r + 0.357580 * g + 0.180423 * b) / 0.950456
    let y = 0.212671 * r + 0.715160 * g + 0.072169 * b
    let z = (0.019334 * r + 0.119193 * g + 0.950227 * b) / 1.088754
    func f(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16 / 116 }
    return (116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z)))
  }

  private static func srgb(_ l: Float, _ a: Float, _ b: Float) -> (UInt8, UInt8, UInt8) {
    let fy = (l + 16) / 116
    func inverse(_ t: Float) -> Float { t > 0.206893 ? t * t * t : (t - 16 / 116) / 7.787 }
    let x = inverse(fy + a / 500) * 0.950456
    let y = inverse(fy)
    let z = inverse(fy - b / 200) * 1.088754
    func encoded(_ v: Float) -> UInt8 {
      let c = min(max(v, 0), 1)
      let s = c <= 0.0031308 ? 12.92 * c : 1.055 * powf(c, 1 / 2.4) - 0.055
      return UInt8((min(max(s, 0), 1) * 255).rounded())
    }
    return (
      encoded(3.240479 * x - 1.53715 * y - 0.498535 * z),
      encoded(-0.969256 * x + 1.875991 * y + 0.041556 * z),
      encoded(0.055648 * x - 0.204043 * y + 1.057311 * z))
  }
}
