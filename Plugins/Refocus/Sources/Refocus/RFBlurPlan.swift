import Foundation

/// The maths of the blur, apart from the pixels: which depth level every pixel is in, and how large the blur disc of
/// every level is, given the point in focus and the blur curve. Pure, so it can be tested without a model or a GPU.
enum RFBlurPlan {
  /// The long side the lens's blur size refers to; the radius scales with the picture.
  static let referenceSide = 1600
  /// How many depth levels the picture is cut into: four steps of the depth map's grey each.
  static let levelCount = 64

  /// The largest blur radius of a picture of this long side, in pixels: the lens says it at 1600.
  static func maxRadius(forLongSide side: Int, lens: RFLens = RFLens()) -> Float {
    lens.maxBlur * Float(side) / Float(referenceSide)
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

  /// The levels of the depth shaped by the user's curve. The curve is read from a fine table, so a big picture costs
  /// no more than a look-up for each pixel.
  static func levels(_ map: RFDepthMap, curve: RFCurve) -> [UInt8] {
    guard curve != .identity else { return levels(map) }
    let steps = 4095
    let table = (0...steps).map { grey(curve.value(Float($0) / Float(steps))) / UInt8(256 / levelCount) }
    return map.near.map { table[Int(min(max($0, 0), 1) * Float(steps) + 0.5)] }
  }

  /// The level in focus: that of the nearness at the click, through the depth curve.
  static func focusLevel(_ map: RFDepthMap, x: Int, y: Int, curve: RFCurve) -> Int {
    Int(grey(curve.value(focusNearness(map, x: x, y: y)))) / (256 / levelCount)
  }

  /// The blur radius of every level, in pixels. The blur curve says how much (0…1 of the largest radius) a level is
  /// blurred that many levels away from the one in focus, so it slides with the focus.
  static func radii(focusLevel: Int, curve: RFCurve, maxRadius: Float) -> [Float] {
    (0..<levelCount).map { level in
      let radius = curve.value(Float(level - focusLevel)) * maxRadius
      return radius < 0.5 ? 0 : radius
    }
  }

  /// The grey picture of the depth as the curve shapes it.
  static func greys(_ map: RFDepthMap, curve: RFCurve) -> [UInt8] {
    let steps = 4095
    let table = (0...steps).map { grey(curve.value(Float($0) / Float(steps))) }
    return map.near.map { table[Int(min(max($0, 0), 1) * Float(steps) + 0.5)] }
  }

  /// How often each depth appears, in `bins` bins, the commonest at 1 (the square root, so the rare ones still show).
  static func histogram(_ map: RFDepthMap, bins: Int = 64) -> [Float] {
    var counts = [Int](repeating: 0, count: bins)
    for value in map.near { counts[min(Int(min(max(value, 0), 1) * Float(bins)), bins - 1)] += 1 }
    let top = Float(counts.max() ?? 0)
    guard top > 0 else { return [Float](repeating: 0, count: bins) }
    return counts.map { (Float($0) / top).squareRoot() }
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
