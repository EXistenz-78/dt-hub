import Foundation
import simd

/// The lens the blur imitates. The starting values give the plain disc of version 1.
struct RFLens: Equatable, Codable, Sendable {
  /// The largest blur radius, in pixels at 1600 on the long side.
  var maxBlur: Float
  /// The blades of the diaphragm, 5…9; 0 for a round one.
  var blades: Int
  /// How far the diaphragm is turned, in degrees.
  var rotation: Float
  /// «Cat's eye»: how much the shape is squeezed towards the corners of the frame, 0…1.
  var catEye: Float
  /// How much more the brightest points weigh in the blur, so lamps stay bright discs, 0…1.
  var highlights: Float

  static let maxBlurRange: ClosedRange<Float> = 16...64
  static let bladeRange = 5...9

  init(maxBlur: Float = 16, blades: Int = 0, rotation: Float = 0, catEye: Float = 0, highlights: Float = 0) {
    func clamp(_ value: Float, _ range: ClosedRange<Float>) -> Float {
      value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : range.lowerBound
    }
    self.maxBlur = clamp(maxBlur, Self.maxBlurRange)
    self.blades = blades <= 0 ? 0 : min(max(blades, Self.bladeRange.lowerBound), Self.bladeRange.upperBound)
    let turn = rotation.isFinite ? rotation.truncatingRemainder(dividingBy: 360) : 0
    self.rotation = turn < 0 ? turn + 360 : turn
    self.catEye = clamp(catEye, 0...1)
    self.highlights = clamp(highlights, 0...1)
  }

  /// What was kept from last time may be out of range: it goes through the same limits.
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      maxBlur: try values.decodeIfPresent(Float.self, forKey: .maxBlur) ?? 16,
      blades: try values.decodeIfPresent(Int.self, forKey: .blades) ?? 0,
      rotation: try values.decodeIfPresent(Float.self, forKey: .rotation) ?? 0,
      catEye: try values.decodeIfPresent(Float.self, forKey: .catEye) ?? 0,
      highlights: try values.decodeIfPresent(Float.self, forKey: .highlights) ?? 0)
  }
}

/// The shape of the blur as the engine needs it: for each row of the window, where the row starts and ends.
enum RFAperture {
  /// The rows from `-reach` to `reach` (`reach` = the radius and a half, rounded up), each as the two ends in pixels
  /// from the centre of the pixel; an empty row has its first end after its last.
  ///
  /// The engine *gathers* (a pixel sums what is around it), so a point of light comes out as the table turned by half a
  /// turn: the table is the shape already turned, and the light shows the shape the right way.
  static func rows(radius: Float, blades: Int, rotation: Float) -> [SIMD2<Float>] {
    let outer = radius + 0.5
    let reach = Int(outer.rounded(.up))
    let empty = SIMD2<Float>(1, -1)
    let normals: [SIMD2<Float>] =
      blades == 0
      ? []
      : (0..<blades).map { k in
        // Half a turn for the gathering, then the middle of side k.
        let angle = Float.pi + rotation * .pi / 180 + (2 * Float(k) + 1) * .pi / Float(blades)
        return SIMD2(cos(angle), sin(angle))
      }
    let apothem = blades == 0 ? outer : outer * cos(.pi / Float(blades))
    return (-reach...reach).map { dy in
      let y = Float(dy)
      var low: Float, high: Float
      if blades == 0 {
        let square = outer * outer - y * y
        if square <= 0.25 { return empty }
        high = square.squareRoot()
        low = -high
      } else {
        low = -outer
        high = outer
        for n in normals {
          let room = apothem - n.y * y
          if n.x > 1e-5 {
            high = min(high, room / n.x)
          } else if n.x < -1e-5 {
            low = max(low, room / n.x)
          } else if room < 0 {
            return empty
          }
        }
        if high - low <= 1 { return empty }
      }
      return SIMD2(low, high)
    }
  }
}

/// The lens and where the picture being blurred lies in the whole frame: «cat's eye» depends on the place, and a
/// full-size render goes band by band.
struct RFOptics: Equatable, Sendable {
  var lens = RFLens()
  var originY = 0
  /// The size of the whole frame; 0 when the picture given to the renderer is the whole of it.
  var frameWidth = 0
  var frameHeight = 0
}
