import CoreGraphics
import Foundation

/// A curve like Photoshop's: points joined by a smooth line that never overshoots them, flat beyond its ends. `y` is
/// 0…1; `x` is whatever the curve is about (the model's depth 0…1, or levels from the one in focus, -63…63).
struct RFCurve: Equatable, Codable, Sendable {
  struct Point: Equatable, Codable, Sendable {
    var x: Float
    var y: Float
  }

  /// In growing `x`, at least two, no two with the same `x`.
  private(set) var points: [Point]

  /// Two points closer than this in `x` are the same one.
  static let minGap: Float = 0.001

  init(_ pairs: [(Float, Float)]) {
    var sorted: [Point] = []
    for (x, y) in pairs.sorted(by: { $0.0 < $1.0 }) {
      let point = Point(x: x, y: min(max(y, 0), 1))
      if let last = sorted.last, x - last.x < Self.minGap { sorted[sorted.count - 1] = point } else { sorted.append(point) }
    }
    if sorted.isEmpty { sorted = [Point(x: 0, y: 0), Point(x: 1, y: 1)] }
    if sorted.count == 1 { sorted.append(Point(x: sorted[0].x + 1, y: sorted[0].y)) }
    points = sorted
  }

  /// What goes in comes out.
  static let identity = RFCurve([(0, 0), (1, 1)])

  /// Sharp for a few levels on both sides of the focus, then rising to the full blur halfway across the range.
  static let defaultBlur = RFCurve([(-63, 1), (-32, 1), (-4, 0), (4, 0), (32, 1), (63, 1)])

  // MARK: Reading

  func value(_ x: Float) -> Float {
    guard let first = points.first, let last = points.last else { return 0 }
    if x <= first.x { return first.y }
    if x >= last.x { return last.y }
    var i = 0
    while x > points[i + 1].x { i += 1 }
    let a = points[i], b = points[i + 1]
    let h = b.x - a.x, t = (x - a.x) / h
    let m0 = tangent(i), m1 = tangent(i + 1)
    let t2 = t * t, t3 = t2 * t
    let y =
      (2 * t3 - 3 * t2 + 1) * a.y + (t3 - 2 * t2 + t) * h * m0 + (-2 * t3 + 3 * t2) * b.y + (t3 - t2) * h * m1
    return min(max(y, 0), 1)
  }

  /// The slope at a point, chosen so the line between two points never leaves them (Fritsch–Carlson).
  private func tangent(_ i: Int) -> Float {
    func slope(_ k: Int) -> Float { (points[k + 1].y - points[k].y) / (points[k + 1].x - points[k].x) }
    if i == 0 { return slope(0) }
    if i == points.count - 1 { return slope(points.count - 2) }
    let a = slope(i - 1), b = slope(i)
    if a * b <= 0 { return 0 }
    let left = points[i].x - points[i - 1].x, right = points[i + 1].x - points[i].x
    let w1 = 2 * right + left, w2 = right + 2 * left
    return (w1 + w2) / (w1 / a + w2 / b)
  }

  // MARK: Changing

  /// Puts a point in (in place of one at the same `x`); gives back where it is.
  @discardableResult
  mutating func add(x: Float, y: Float) -> Int {
    let point = Point(x: x, y: min(max(y, 0), 1))
    if let same = points.firstIndex(where: { abs($0.x - x) < Self.minGap }) {
      points[same] = point
      return same
    }
    let index = points.firstIndex { $0.x > x } ?? points.count
    points.insert(point, at: index)
    return index
  }

  /// Moves a point; it cannot pass its neighbours.
  mutating func move(_ index: Int, x: Float, y: Float) {
    guard points.indices.contains(index) else { return }
    var x = x
    if index > 0 { x = max(x, points[index - 1].x + Self.minGap * 2) }
    if index < points.count - 1 { x = min(x, points[index + 1].x - Self.minGap * 2) }
    points[index] = Point(x: x, y: min(max(y, 0), 1))
  }

  /// Takes a point out; two always stay.
  mutating func remove(_ index: Int) {
    guard points.count > 2, points.indices.contains(index) else { return }
    points.remove(at: index)
  }

  // MARK: As text

  /// `"x:y, x:y"`, with `x` and `y` multiplied by `scale` (e.g. percentages).
  func text(scale: (x: Float, y: Float)) -> String {
    func number(_ v: Float) -> String {
      let rounded = (v * 100).rounded() / 100
      return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
    return points.map { "\(number($0.x * scale.x)):\(number($0.y * scale.y))" }.joined(separator: ", ")
  }

  /// The curve of such a text: at least two points, `x` inside `xRange` (before scaling), `y` 0…1, growing `x`.
  init?(text: String, xRange: ClosedRange<Float>, scale: (x: Float, y: Float)) {
    var pairs: [(Float, Float)] = []
    for part in text.split(separator: ",", omittingEmptySubsequences: false) {
      let numbers = part.split(separator: ":", omittingEmptySubsequences: false).map { Float($0.trimmingCharacters(in: .whitespaces)) }
      guard numbers.count == 2, let rawX = numbers[0], let rawY = numbers[1] else { return nil }
      let x = rawX / scale.x, y = rawY / scale.y
      guard xRange.contains(x), (0...1).contains(y), pairs.last.map({ x - $0.0 >= Self.minGap }) ?? true else { return nil }
      pairs.append((x, y))
    }
    guard pairs.count >= 2 else { return nil }
    self.init(pairs)
  }
}

/// The pointer on a curve editor, apart from the drawing: what a press, a drag and a double click do. The box shows the
/// `x` of `visible` (where a point at `x` is drawn at `x + shift`) and `y` 0…1, zero at the bottom.
struct RFCurveEditing {
  var curve: RFCurve
  var visible: ClosedRange<Float>
  var shift: Float

  /// How near a press must be to a point to take it, and how long between the two clicks of a double click.
  static let grab: CGFloat = 12
  static let doubleClick: TimeInterval = 0.35
  /// How far out of the box (above or below) a dragged point is thrown away.
  static let throwAway: CGFloat = 30

  private var dragged: Int?
  private var lastPress: (place: CGPoint, time: TimeInterval)?

  init(curve: RFCurve, visible: ClosedRange<Float>, shift: Float) {
    self.curve = curve
    self.visible = visible
    self.shift = shift
  }

  /// Where the curve's point `(x, y)` is drawn in a box of `size`.
  func place(x: Float, y: Float, in size: CGSize) -> CGPoint {
    let span = visible.upperBound - visible.lowerBound
    return CGPoint(
      x: CGFloat((x + shift - visible.lowerBound) / span) * size.width, y: CGFloat(1 - y) * size.height)
  }

  private func value(at point: CGPoint, in size: CGSize) -> (x: Float, y: Float) {
    let span = visible.upperBound - visible.lowerBound
    let inside = min(max(point.x, 0), size.width)
    return (
      visible.lowerBound + Float(inside / max(size.width, 1)) * span - shift,
      min(max(1 - Float(point.y / max(size.height, 1)), 0), 1))
  }

  private func nearest(_ point: CGPoint, in size: CGSize) -> Int? {
    let found = curve.points.enumerated().map { i, p -> (Int, CGFloat) in
      let at = place(x: p.x, y: p.y, in: size)
      return (i, hypot(at.x - point.x, at.y - point.y))
    }.min { $0.1 < $1.1 }
    return found.flatMap { $0.1 <= Self.grab ? $0.0 : nil }
  }

  /// A press: takes the point under it; a second press at the same place soon after removes that point, or puts one in.
  mutating func press(_ point: CGPoint, in size: CGSize, time: TimeInterval) {
    let double = lastPress.map { time - $0.time <= Self.doubleClick && hypot($0.place.x - point.x, $0.place.y - point.y) <= Self.grab } ?? false
    lastPress = double ? nil : (point, time)
    let hit = nearest(point, in: size)
    if double {
      if let hit {
        curve.remove(hit)
        dragged = nil
      } else {
        let at = value(at: point, in: size)
        dragged = curve.add(x: at.x, y: at.y)
      }
    } else {
      dragged = hit
    }
  }

  mutating func drag(_ point: CGPoint, in size: CGSize) {
    guard let index = dragged else { return }
    if (point.y < -Self.throwAway || point.y > size.height + Self.throwAway), curve.points.count > 2 {
      curve.remove(index)
      dragged = nil
      return
    }
    let at = value(at: point, in: size)
    curve.move(index, x: at.x, y: at.y)
  }

  mutating func release() {
    dragged = nil
  }
}
