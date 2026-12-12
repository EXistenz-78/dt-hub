import CoreGraphics
import Foundation

/// The same blur as the Metal kernel, in plain Swift on RGBA bytes: the reference the GPU is compared with.
enum RFReference {
  /// `coc` is signed: negative is in front of the focus (it spreads over what lies behind), positive behind it.
  static func render(rgba: [UInt8], width: Int, height: Int, coc: [Float], maxRadius: Float = 16) -> [UInt8] {
    var out = rgba
    func linear(_ byte: UInt8) -> Float { pow(Float(byte) / 255, 2.2) }
    func value(_ x: Int, _ y: Int) -> Float { min(max(coc[y * width + x], -maxRadius), maxRadius) }
    // How far a blurred foreground nearby can reach: the largest foreground radius in a square window.
    let window = Int(maxRadius.rounded(.up))
    var reach = [Float](repeating: 0, count: width * height)
    for y in 0..<height {
      for x in 0..<width {
        var m: Float = 0
        for yy in max(y - window, 0)...min(y + window, height - 1) {
          for xx in max(x - window, 0)...min(x + window, width - 1) { m = max(m, -value(xx, yy)) }
        }
        reach[y * width + x] = m
      }
    }
    for y in 0..<height {
      for x in 0..<width {
        let c = value(x, y), a = abs(c)
        let radius = c < 0 ? a : max(a, reach[y * width + x])
        let i = (y * width + x) * 4
        out[i + 3] = 255
        if radius < 0.5 { continue }
        var sum: [Float] = [linear(rgba[i]), linear(rgba[i + 1]), linear(rgba[i + 2])]
        var weights: Float = 1
        let count = min(max(Int(radius * radius * 1.2) + 8, 8), 128)
        for k in 0..<count {
          let angle = Float(k) * 2.39996323
          let distance = radius * (Float(k) + 0.5).squareRoot() / Float(count).squareRoot()
          let qx = min(max(Int((Float(x) + cos(angle) * distance).rounded()), 0), width - 1)
          let qy = min(max(Int((Float(y) + sin(angle) * distance).rounded()), 0), height - 1)
          let cs = value(qx, qy)
          let w: Float
          if cs < 0 {
            w = min(max(-cs - distance + 1, 0), 1)
          } else if c < 0 {
            w = min(max(a - distance + 1, 0), 1)
          } else if c >= 0.5 {
            w = min(max(min(cs, c) - distance + 1, 0), 1)
          } else {
            w = 0
          }
          if w <= 0 { continue }
          let j = (qy * width + qx) * 4
          sum[0] += w * linear(rgba[j]); sum[1] += w * linear(rgba[j + 1]); sum[2] += w * linear(rgba[j + 2])
          weights += w
        }
        for c in 0..<3 { out[i + c] = UInt8(min(max(pow(sum[c] / weights, 1 / 2.2) * 255, 0), 255).rounded()) }
      }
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
