import CoreGraphics
import Foundation
import Testing

@testable import Refocus

@Suite("RFCurve")
struct RFCurveTests {
  @Test func theIdentityGivesBackWhatGoesIn() {
    let curve = RFCurve.identity
    for x: Float in [0, 0.1, 0.33, 0.5, 0.9, 1] { #expect(abs(curve.value(x) - x) < 1e-4) }
  }

  @Test func itPassesThroughItsPointsAndStaysInsideThem() {
    let curve = RFCurve([(0, 0), (0.2, 0.7), (0.6, 0.8), (1, 1)])
    for p in curve.points { #expect(abs(curve.value(p.x) - p.y) < 1e-4) }
    var last: Float = 0
    for i in 0...200 {
      let y = curve.value(Float(i) / 200)
      #expect(y >= last - 1e-5 && y <= 1, "rising points give a rising curve, no overshoot")
      last = y
    }
  }

  @Test func itMayGoUpAndDownWithoutOvershooting() {
    let curve = RFCurve([(0, 1), (0.5, 0), (1, 1)])
    #expect(curve.value(0.5) == 0 && curve.value(0.25) > 0 && curve.value(0.25) < 1)
    #expect((0...100).allSatisfy { (0...1).contains(curve.value(Float($0) / 100)) })
  }

  @Test func outsideItsEndsItStaysFlat() {
    let curve = RFCurve([(10, 0.25), (20, 0.75)])
    #expect(curve.value(-5) == 0.25 && curve.value(99) == 0.75)
  }

  @Test func pointsAreAddedMovedAndRemovedKeepingTheirOrder() {
    var curve = RFCurve.identity
    let index = curve.add(x: 0.5, y: 0.9)
    #expect(index == 1 && curve.points.count == 3)
    curve.move(1, x: 2, y: -1)
    #expect(curve.points[1].x < curve.points[2].x && curve.points[1].x > curve.points[0].x, "it cannot pass a neighbour")
    #expect(curve.points[1].y == 0, "y is kept in 0…1")
    curve.remove(1)
    #expect(curve.points.count == 2)
    curve.remove(0)
    #expect(curve.points.count == 2, "a curve keeps two points")
  }

  @Test func aPointAddedOnTopOfAnotherReplacesIt() {
    var curve = RFCurve.identity
    let index = curve.add(x: 0, y: 0.4)
    #expect(index == 0 && curve.points.count == 2 && curve.points[0].y == 0.4)
  }

  @Test func theTextFormGoesBackAndForth() throws {
    let curve = try #require(RFCurve(text: "0:0, 0.5:0.25 ,1:1", xRange: 0...1, scale: (1, 1)))
    #expect(curve.points.map(\.y) == [0, 0.25, 1])
    let percent = try #require(RFCurve(text: "-63:100, 0:0, 63:100", xRange: -63...63, scale: (1, 100)))
    #expect(percent.value(63) == 1 && percent.value(0) == 0)
    #expect(RFCurve(text: percent.text(scale: (1, 100)), xRange: -63...63, scale: (1, 100)) == percent)
  }

  @Test(arguments: ["", "0:0", "0:0, x:1", "0:0, 1:200", "-70:0, 63:1", "0:0 1:1", "1:1, 1:0"])
  func aBadTextIsRefused(text: String) {
    #expect(RFCurve(text: text, xRange: -63...63, scale: (1, 100)) == nil)
  }

  @Test func theDefaultBlurIsSharpNearTheFocusAndFullFarAway() {
    let curve = RFCurve.defaultBlur
    #expect(curve.value(0) == 0 && curve.value(4) == 0 && curve.value(-4) == 0)
    #expect(curve.value(40) == 1 && curve.value(-63) == 1)
    #expect(curve.value(18) > 0.2 && curve.value(18) < 0.8)
  }
}

@Suite("RFCurveEditing")
struct RFCurveEditingTests {
  private let size = CGSize(width: 300, height: 100)

  private func editing(_ curve: RFCurve = .identity) -> RFCurveEditing {
    RFCurveEditing(curve: curve, visible: 0...1, shift: 0)
  }

  @Test func pointsAreDrawnWithZeroAtTheBottom() {
    let e = editing()
    #expect(e.place(x: 0, y: 0, in: size) == CGPoint(x: 0, y: 100))
    #expect(e.place(x: 1, y: 1, in: size) == CGPoint(x: 300, y: 0))
  }

  @Test func draggingAPointMovesIt() {
    var e = editing(RFCurve([(0, 0), (0.5, 0.5), (1, 1)]))
    e.press(CGPoint(x: 151, y: 52), in: size, time: 0)
    e.drag(CGPoint(x: 90, y: 20), in: size)
    e.release()
    #expect(abs(e.curve.points[1].x - 0.3) < 0.01 && abs(e.curve.points[1].y - 0.8) < 0.01)
  }

  @Test func aDoubleClickAddsAPointAndOnAPointRemovesIt() {
    var e = editing()
    e.press(CGPoint(x: 150, y: 20), in: size, time: 0)
    e.release()
    #expect(e.curve.points.count == 2, "one click alone adds nothing")
    e.press(CGPoint(x: 151, y: 21), in: size, time: 0.2)
    e.release()
    #expect(e.curve.points.count == 3)
    e.press(CGPoint(x: 151, y: 21), in: size, time: 2)
    e.release()
    e.press(CGPoint(x: 151, y: 21), in: size, time: 2.2)
    e.release()
    #expect(e.curve.points.count == 2)
  }

  @Test func draggingAPointWellOutsideTheBoxRemovesIt() {
    var e = editing(RFCurve([(0, 0), (0.5, 0.5), (1, 1)]))
    e.press(CGPoint(x: 150, y: 50), in: size, time: 0)
    e.drag(CGPoint(x: 150, y: 160), in: size)
    e.release()
    #expect(e.curve.points.count == 2)
  }

  /// The blur curve is stored around the focus and shown over the levels: the click slides it.
  @Test func aShiftedCurveIsEditedWhereItIsShown() {
    var e = RFCurveEditing(curve: .defaultBlur, visible: 0...63, shift: 20)
    let zero = e.place(x: 0, y: 0, in: CGSize(width: 630, height: 100))
    #expect(abs(zero.x - 200) < 0.01, "offset 0 is shown at level 20")
    e.press(CGPoint(x: 400, y: 50), in: CGSize(width: 630, height: 100), time: 0)
    e.release()
    e.press(CGPoint(x: 400, y: 50), in: CGSize(width: 630, height: 100), time: 0.1)
    e.release()
    #expect(e.curve.points.contains { abs($0.x - 20) < 0.01 }, "level 40 is offset 20 from the focus")
  }
}
