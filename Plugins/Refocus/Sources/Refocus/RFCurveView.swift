import DTHubDesign
import SwiftUI

/// The curve editor: the box with its grid, the histogram or the focus line behind, the curve and its points. What the
/// pointer does is in `RFCurveEditing`; this draws it.
struct RFCurveView: View {
  let curve: RFCurve
  let visible: ClosedRange<Float>
  let shift: Float
  var histogram: [Float] = []
  /// A vertical line at this `x` of the box (the level in focus).
  var marker: Float?
  let change: (RFCurve) -> Void

  @State private var editing = RFCurveEditing(curve: .identity, visible: 0...1, shift: 0)
  @State private var pressed = false

  static let height: CGFloat = 180
  /// Room round the curve's box, so a point on an edge shows whole and can be taken.
  static let inset: CGFloat = 8

  var body: some View {
    GeometryReader { geometry in
      let inset = Self.inset
      let size = CGSize(width: max(geometry.size.width - 2 * inset, 1), height: max(geometry.size.height - 2 * inset, 1))
      let shown = RFCurveEditing(curve: curve, visible: visible, shift: shift)
      Canvas { context, _ in
        var context = context
        context.translateBy(x: inset, y: inset)
        draw(context, size: size, shown: shown)
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { value in
            editing.curve = curve
            editing.visible = visible
            editing.shift = shift
            if !pressed {
              pressed = true
              editing.press(Self.inner(value.startLocation), in: size, time: value.time.timeIntervalSinceReferenceDate)
            }
            editing.drag(Self.inner(value.location), in: size)
            if editing.curve != curve { change(editing.curve) }
          }
          .onEnded { _ in
            pressed = false
            editing.release()
          })
    }
    .frame(height: Self.height)
    .background(RoundedRectangle(cornerRadius: DS.minorRadius, style: .continuous).fill(Color.primary.opacity(0.06)))
    .accessibilityLabel(L.text(.curve))
  }

  /// A pointer place in the box, from one in the whole view.
  private static func inner(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - inset, y: point.y - inset) }

  private func draw(_ context: GraphicsContext, size: CGSize, shown: RFCurveEditing) {
    var grid = Path()
    for i in 1..<4 {
      let x = size.width * CGFloat(i) / 4, y = size.height * CGFloat(i) / 4
      grid.move(to: CGPoint(x: x, y: 0))
      grid.addLine(to: CGPoint(x: x, y: size.height))
      grid.move(to: CGPoint(x: 0, y: y))
      grid.addLine(to: CGPoint(x: size.width, y: y))
    }
    context.stroke(grid, with: .color(.primary.opacity(0.1)), lineWidth: 1)
    let width = size.width / CGFloat(max(histogram.count, 1))
    for (i, value) in histogram.enumerated() {
      let high = CGFloat(value) * size.height
      context.fill(
        Path(CGRect(x: CGFloat(i) * width, y: size.height - high, width: width, height: high)),
        with: .color(.primary.opacity(0.14)))
    }
    let span = visible.upperBound - visible.lowerBound
    if let marker {
      let x = CGFloat((marker - visible.lowerBound) / span) * size.width
      var line = Path()
      line.move(to: CGPoint(x: x, y: 0))
      line.addLine(to: CGPoint(x: x, y: size.height))
      context.stroke(line, with: .color(.primary.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
    }
    var line = Path()
    let steps = max(Int(size.width / 2), 2)
    for i in 0...steps {
      let x = visible.lowerBound + span * Float(i) / Float(steps)
      let point = shown.place(x: x - shift, y: curve.value(x - shift), in: size)
      if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
    }
    context.stroke(line, with: .color(DS.accent), lineWidth: 2)
    for p in curve.points {
      let at = shown.place(x: p.x, y: p.y, in: size)
      guard at.x >= -1, at.x <= size.width + 1 else { continue }
      let dot = Path(ellipseIn: CGRect(x: at.x - 4.5, y: at.y - 4.5, width: 9, height: 9))
      context.fill(dot, with: .color(.white))
      context.stroke(dot, with: .color(.black.opacity(0.5)), lineWidth: 1)
    }
  }
}
