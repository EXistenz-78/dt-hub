import CoreGraphics
import Foundation

/// Makes the edges of a depth map follow the edges of the picture. Depth Anything works at about 1000 px and its map, brought
/// back to the picture's size, has soft edges that do not meet the picture's own: a hair or a thin branch ends up with the
/// depth of what is behind it, and the blur leaves a halo. A *guided filter* (He, Sun, Tang) fixes that: inside every small
/// window the refined depth is a straight-line function of the picture's brightness, so where the picture has a sharp edge
/// the depth gets one too, and a thin dark line on a bright wall keeps the depth of the line. It needs no model, runs once
/// per picture, and the sliders never wait for it.
enum RFDepthRefiner {
  /// What the plug-in uses for `epsilon`: a brightness change of about a tenth (squared) counts as an edge.
  static let epsilon: Float = 1e-2

  /// The window radius, in pixels: 8 at 1600 px on the long side, in proportion to the picture, at least 2.
  static func radius(forLongSide side: Int) -> Int { max(2, Int((Double(side) / 200).rounded())) }

  /// The picture's brightness, 0…1 (Rec. 709 weights), one value per pixel, row by row.
  static func luma(of image: CGImage) -> [Float]? {
    guard let bytes = RFImage.rgbaBytes(image) else { return nil }
    var out = [Float](repeating: 0, count: image.width * image.height)
    for i in out.indices {
      out[i] = (0.2126 * Float(bytes[i * 4]) + 0.7152 * Float(bytes[i * 4 + 1]) + 0.0722 * Float(bytes[i * 4 + 2])) / 255
    }
    return out
  }

  /// The map refined with the picture's brightness as the guide. `epsilon` says how much brightness change counts as an
  /// edge (smaller keeps more of the picture's detail). A guide of the wrong size or a radius below 1 gives the map back
  /// unchanged; the result never leaves the range of the map.
  static func refine(_ map: RFDepthMap, guide: [Float], radius: Int, epsilon: Float) -> RFDepthMap {
    let n = map.width * map.height
    guard radius >= 1, n > 0, guide.count == n, map.near.count == n else { return map }
    let w = map.width, h = map.height, p = map.near
    let meanI = box(guide, w, h, radius)
    let meanP = box(p, w, h, radius)
    var ip = [Float](repeating: 0, count: n), ii = ip
    for i in 0..<n {
      ip[i] = guide[i] * p[i]
      ii[i] = guide[i] * guide[i]
    }
    let meanIP = box(ip, w, h, radius), meanII = box(ii, w, h, radius)
    var a = [Float](repeating: 0, count: n), b = a
    for i in 0..<n {
      let variance = meanII[i] - meanI[i] * meanI[i]
      let covariance = meanIP[i] - meanI[i] * meanP[i]
      a[i] = covariance / (variance + epsilon)
      b[i] = meanP[i] - a[i] * meanI[i]
    }
    let meanA = box(a, w, h, radius), meanB = box(b, w, h, radius)
    let low = p.min() ?? 0, high = p.max() ?? 1
    var out = p
    for i in 0..<n {
      let q = meanA[i] * guide[i] + meanB[i]
      out[i] = q.isFinite ? min(max(q, low), high) : p[i]
    }
    return RFDepthMap(width: w, height: h, near: out)
  }

  /// The mean over a square window of the given radius, the window cut at the edges of the map (so the mean is of the
  /// pixels that are there). Running sums, so the cost does not depend on the radius.
  private static func box(_ values: [Float], _ width: Int, _ height: Int, _ radius: Int) -> [Float] {
    var horizontal = [Float](repeating: 0, count: values.count)
    var prefix = [Double](repeating: 0, count: max(width, height) + 1)
    for y in 0..<height {
      for x in 0..<width { prefix[x + 1] = prefix[x] + Double(values[y * width + x]) }
      for x in 0..<width {
        let from = max(x - radius, 0), to = min(x + radius, width - 1)
        horizontal[y * width + x] = Float((prefix[to + 1] - prefix[from]) / Double(to - from + 1))
      }
    }
    var result = [Float](repeating: 0, count: values.count)
    for x in 0..<width {
      for y in 0..<height { prefix[y + 1] = prefix[y] + Double(horizontal[y * width + x]) }
      for y in 0..<height {
        let from = max(y - radius, 0), to = min(y + radius, height - 1)
        result[y * width + x] = Float((prefix[to + 1] - prefix[from]) / Double(to - from + 1))
      }
    }
    return result
  }
}
