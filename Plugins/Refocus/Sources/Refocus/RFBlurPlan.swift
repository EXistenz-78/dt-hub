import Foundation

/// The maths of the blur, apart from the pixels: how large the blur disc of every pixel is, given the depth map, the
/// point in focus and the depth of field. Pure, so it can be tested without a model or a GPU.
enum RFBlurPlan {
  /// The slider of version 1: half the width of the sharp zone, as a fraction of the depth range.
  static let defaultBand: Float = 0.07
  static let maxBand: Float = 0.3
  /// The blur radius, in pixels, at this long side; it scales with the picture.
  static let referenceSide = 1600
  static let referenceRadius: Float = 16
  /// The radius of the gaussian that softens the radius map, so the focus does not jump from plane to plane.
  static let smoothing: Float = 2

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

  /// The blur radius of every pixel, in pixels: `d = |n − n_focus| / (max n − min n)`, then
  /// `clamp((d − band) / max(0.5 − band, 0.05), 0, 1) · maxRadius`, softened with a gaussian. The sign says on which side
  /// of the focus the pixel is: **negative is nearer than the focus** (a foreground, whose blur spreads over what lies
  /// behind it), positive is the focus plane and everything behind it. The size is smoothed, the sign is not, so two
  /// planes on opposite sides of the focus leave no sharp seam between them. A map with no depth (a flat wall) gives no
  /// blur at all.
  static func circleOfConfusion(
    _ map: RFDepthMap, focusNearness: Float, band: Float, maxRadius: Float
  ) -> [Float] {
    var low = Float.greatestFiniteMagnitude, high = -Float.greatestFiniteMagnitude
    for value in map.near {
      low = min(low, value)
      high = max(high, value)
    }
    let range = high - low
    guard map.width > 0, map.height > 0, range > 1e-6, maxRadius > 0 else {
      return [Float](repeating: 0, count: map.near.count)
    }
    let band = min(max(band, 0), 0.5)
    let slope = max(0.5 - band, 0.05)
    var radius = map.near.map { value -> Float in
      let d = abs(value - focusNearness) / range
      return min(max((d - band) / slope, 0), 1) * maxRadius
    }
    radius = gaussian(radius, width: map.width, height: map.height, sigma: smoothing)
    return zip(radius, map.near).map { size, value in
      let clamped = min(max(size, 0), maxRadius)
      return value > focusNearness ? -clamped : clamped
    }
  }

  /// The radius map of a small picture for some rows of the full-size one: bilinear, and every radius multiplied by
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

  /// A separable gaussian, the edges repeated.
  private static func gaussian(_ values: [Float], width: Int, height: Int, sigma: Float) -> [Float] {
    let reach = Int((3 * sigma).rounded(.up))
    var kernel = (-reach...reach).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
    let sum = kernel.reduce(0, +)
    kernel = kernel.map { $0 / sum }
    var horizontal = [Float](repeating: 0, count: values.count)
    for y in 0..<height {
      for x in 0..<width {
        var total: Float = 0
        for k in -reach...reach { total += kernel[k + reach] * values[y * width + min(max(x + k, 0), width - 1)] }
        horizontal[y * width + x] = total
      }
    }
    var result = [Float](repeating: 0, count: values.count)
    for y in 0..<height {
      for x in 0..<width {
        var total: Float = 0
        for k in -reach...reach { total += kernel[k + reach] * horizontal[min(max(y + k, 0), height - 1) * width + x] }
        result[y * width + x] = total
      }
    }
    return result
  }
}
