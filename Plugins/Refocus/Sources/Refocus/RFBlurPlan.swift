import Foundation

/// The maths of the blur, apart from the pixels: which depth level every pixel is in, and how large the blur disc of
/// every level is, given the point in focus and the depth of field. Pure, so it can be tested without a model or a GPU.
enum RFBlurPlan {
  /// The slider of version 1: half the width of the sharp zone, as a fraction of the depth range.
  static let defaultBand: Float = 0.07
  static let maxBand: Float = 0.3
  /// The blur radius, in pixels, at this long side; it scales with the picture.
  static let referenceSide = 1600
  static let referenceRadius: Float = 16
  /// How many depth levels the picture is cut into: four steps of the depth map's grey each.
  static let levelCount = 64

  static func maxRadius(forLongSide side: Int) -> Float {
    referenceRadius * Float(side) / Float(referenceSide)
  }

  /// The nearness of the plane in focus: the median of a 13×13 window around the click, clamped to the map.
  static func focusNearness(_ map: RFDepthMap, x: Int, y: Int) -> Float {
    guard map.width > 0, map.height > 0 else { return 0 }
    let cx = min(max(x, 0), map.width - 1), cy = min(max(y, 0), map.height - 1)
    var values: [Float] = []
    for yy in max(cy - 6, 0)...min(cy + 6, map.height - 1) {
      for xx in max(cx - 6, 0)...min(cx + 6, map.width - 1) { values.append(map.near[yy * map.width + xx]) }
    }
    values.sort()
    return values[values.count / 2]
  }

  /// The grey of a nearness as the depth map has it when saved as an 8-bit picture: a whole number, 0 far, 255 near.
  static func grey(_ nearness: Float) -> UInt8 { UInt8(min(max(nearness, 0), 1) * 255) }

  /// The level of every pixel. A pixel is in one level only, 0 the farthest.
  static func levels(_ map: RFDepthMap) -> [UInt8] {
    map.near.map { grey($0) / UInt8(256 / levelCount) }
  }

  /// The blur radius of every level, in pixels, by how many levels it is from the one in focus:
  /// `d = |level − focus| / 63`, then `clamp((d − band) / max(0.5 − band, 0.05), 0, 1) · maxRadius`.
  static func radii(focusLevel: Int, band: Float, maxRadius: Float) -> [Float] {
    let band = min(max(band, 0), 0.5)
    let slope = max(0.5 - band, 0.05)
    return (0..<levelCount).map { level in
      let d = Float(abs(level - focusLevel)) / Float(levelCount - 1)
      let radius = min(max((d - band) / slope, 0), 1) * maxRadius
      return radius < 0.5 ? 0 : radius
    }
  }

  /// A map (the depth) of a small picture for some rows of the full-size one: bilinear, and every radius multiplied by
  /// `radiusScale` (the full picture is that many times larger, so a blur of the same look is that many pixels wide).
  static func expand(
    _ coc: [Float], width: Int, height: Int, toWidth: Int, toHeight: Int, rows: Range<Int>, radiusScale: Float
  ) -> [Float] {
    guard width > 0, height > 0, toWidth > 0, toHeight > 0, coc.count == width * height else {
      return [Float](repeating: 0, count: max(rows.count, 0) * max(toWidth, 0))
    }
    var out = [Float](repeating: 0, count: rows.count * toWidth)
    let xRatio = Float(width) / Float(toWidth), yRatio = Float(height) / Float(toHeight)
    var xs = [(Int, Int, Float)](repeating: (0, 0, 0), count: toWidth)
    for x in 0..<toWidth {
      let position = min(max((Float(x) + 0.5) * xRatio - 0.5, 0), Float(width - 1))
      let low = Int(position)
      xs[x] = (low, min(low + 1, width - 1), position - Float(low))
    }
    for (index, y) in rows.enumerated() {
      let position = min(max((Float(y) + 0.5) * yRatio - 0.5, 0), Float(height - 1))
      let top = Int(position), bottom = min(top + 1, height - 1), fraction = position - Float(top)
      for x in 0..<toWidth {
        let (left, right, across) = xs[x]
        let upper = coc[top * width + left] * (1 - across) + coc[top * width + right] * across
        let lower = coc[bottom * width + left] * (1 - across) + coc[bottom * width + right] * across
        out[index * toWidth + x] = (upper * (1 - fraction) + lower * fraction) * radiusScale
      }
    }
    return out
  }
}
