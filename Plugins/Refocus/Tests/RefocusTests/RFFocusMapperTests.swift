import CoreGraphics
import Testing

@testable import Refocus

@Suite("RFFocusMapper")
struct RFFocusMapperTests {
  @Test func theCentreOfTheViewIsTheCentreOfThePicture() throws {
    let p = try #require(RFFocusMapper.fraction(point: CGPoint(x: 200, y: 150), in: CGSize(width: 400, height: 300), imageSize: CGSize(width: 4000, height: 3000)))
    #expect(abs(p.x - 0.5) < 1e-9 && abs(p.y - 0.5) < 1e-9)
  }

  @Test func theTopLeftOfThePictureIsZero() throws {
    // A wide picture in a square view: bars above and below, the picture starts at y = 100.
    let p = try #require(RFFocusMapper.fraction(point: CGPoint(x: 0, y: 100), in: CGSize(width: 400, height: 400), imageSize: CGSize(width: 400, height: 200)))
    #expect(abs(p.x) < 1e-9 && abs(p.y) < 1e-9)
  }

  @Test func aClickOnTheBarsIsNothing() {
    let view = CGSize(width: 400, height: 400), picture = CGSize(width: 400, height: 200)
    #expect(RFFocusMapper.fraction(point: CGPoint(x: 200, y: 50), in: view, imageSize: picture) == nil)
    #expect(RFFocusMapper.fraction(point: CGPoint(x: 200, y: 350), in: view, imageSize: picture) == nil)
    #expect(RFFocusMapper.fraction(point: CGPoint(x: 10, y: 10), in: .zero, imageSize: picture) == nil)
    #expect(RFFocusMapper.fraction(point: CGPoint(x: 10, y: 10), in: view, imageSize: .zero) == nil)
  }

  @Test func aTallPictureHasBarsOnTheSides() throws {
    let view = CGSize(width: 400, height: 400), picture = CGSize(width: 100, height: 200)  // shown 200 wide, from x = 100
    #expect(RFFocusMapper.fraction(point: CGPoint(x: 50, y: 200), in: view, imageSize: picture) == nil)
    let p = try #require(RFFocusMapper.fraction(point: CGPoint(x: 300, y: 400), in: view, imageSize: picture))
    #expect(abs(p.x - 1) < 1e-9 && abs(p.y - 1) < 1e-9)
  }

  @Test func theMarkerGoesBackToTheSamePlace() throws {
    let view = CGSize(width: 500, height: 300), picture = CGSize(width: 3000, height: 3000)
    let at = RFFocusMapper.point(fraction: CGPoint(x: 0.25, y: 0.75), in: view, imageSize: picture)
    let back = try #require(RFFocusMapper.fraction(point: at, in: view, imageSize: picture))
    #expect(abs(back.x - 0.25) < 1e-9 && abs(back.y - 0.75) < 1e-9)
  }
}
