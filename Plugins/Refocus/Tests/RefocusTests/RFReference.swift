import CoreGraphics
import Foundation

/// The same layered blur as the Metal kernels, in plain Swift and summing the disc pixel by pixel row: the reference the
/// GPU is compared with. Far level first; each level holds only its own pixels.
enum RFReference {
  static func render(rgba: [UInt8], width: Int, height: Int, levels: [UInt8], radii: [Float]) -> [UInt8] {
    var colour = [Float](repeating: 0, count: width * height * 3)
    var total = [Float](repeating: 0, count: width * height)
    let linear = rgba.map { pow(Float($0) / 255, 2.2) }
    for level in 0..<64 {
      let inside = levels.map { Int($0) == level }
      if !inside.contains(true) { continue }
      let r = radii[level]
      let n = r < 0.5 ? 0 : Int((r + 0.5).rounded(.up))
      for y in 0..<height {
        for x in 0..<width {
          var sum: [Float] = [0, 0, 0]
          var alpha: Float = 0
          var area: Float = 0
          for dy in -n...n {
            let yy = y + dy
            if yy < 0 || yy >= height { continue }
            var half: Float = 0
            if n > 0 {
              let square = (r + 0.5) * (r + 0.5) - Float(dy * dy)
              if square <= 0.25 { continue }
              half = square.squareRoot() - 0.5
            }
            let from = max(Float(x) - half, 0), to = min(Float(x) + 1 + half, Float(width))
            area += to - from
            for xx in Int(from)..<min(Int(to.rounded(.up)), width) {
              let share = min(to, Float(xx + 1)) - max(from, Float(xx))
              let j = yy * width + xx
              if share <= 0 || !inside[j] { continue }
              for c in 0..<3 { sum[c] += share * linear[j * 4 + c] }
              alpha += share
            }
          }
          let i = y * width + x
          let a = alpha / area
          for c in 0..<3 { colour[i * 3 + c] = sum[c] / area + colour[i * 3 + c] * (1 - a) }
          total[i] = a + total[i] * (1 - a)
        }
      }
    }
    var out = rgba
    for i in 0..<width * height {
      for c in 0..<3 {
        let v = colour[i * 3 + c] / max(total[i], 1e-6)
        out[i * 4 + c] = UInt8(min(max(pow(max(v, 0), 1 / 2.2) * 255, 0), 255).rounded())
      }
      out[i * 4 + 3] = 255
    }
    return out
  }
}

enum RFTestImage {
  static func make(width: Int, height: Int, _ pixel: (Int, Int) -> (UInt8, UInt8, UInt8)) -> (CGImage, [UInt8]) {
    var bytes = [UInt8](repeating: 255, count: width * height * 4)
    for y in 0..<height {
      for x in 0..<width {
        let (r, g, b) = pixel(x, y)
        let i = (y * width + x) * 4
        bytes[i] = r; bytes[i + 1] = g; bytes[i + 2] = b
      }
    }
    return (image(rgba: bytes, width: width, height: height), bytes)
  }

  static func image(rgba: [UInt8], width: Int, height: Int) -> CGImage {
    let provider = CGDataProvider(data: Data(rgba) as CFData)!
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
      shouldInterpolate: false, intent: .defaultIntent)!
  }

  static func bytes(of image: CGImage) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(
      data: &out, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return out
  }
}
