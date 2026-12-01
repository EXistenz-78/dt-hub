import CoreGraphics
import Foundation
import HubKit
import Testing

@testable import HubCore

struct ResultCompareTests {
  func result(file: URL? = nil, video: Bool = false, width: Int = 8) -> GeneratedImage {
    var made = GeneratedImage(
      image: testImage(width: width, height: width), job: GenerationJob(prompt: "p", model: "m.ckpt", parameters: .default),
      date: .now, fileURL: file, saveError: nil)
    if video { made.videoURL = URL(fileURLWithPath: "/tmp/clip.mp4") }
    return made
  }

  @Test func twoPicturesCompareWithTheOlderOnTheLeft() {
    let (newer, middle, older) = (result(), result(), result())
    let pair = ResultCompare.of(selected: [newer.id, older.id], newestFirst: [newer, middle, older], isRunning: false)
    #expect(pair?.before == older.id && pair?.after == newer.id)
  }

  @Test func onlyExactlyTwoPicturesCompare() {
    let all = [result(), result(), result()]
    for count in [0, 1, 3] {
      #expect(ResultCompare.of(selected: Set(all.prefix(count).map(\.id)), newestFirst: all, isRunning: false) == nil)
    }
  }

  @Test func aClipOrARunningGenerationDoesNotCompare() {
    let (picture, clip, other) = (result(), result(video: true), result())
    #expect(ResultCompare.of(selected: [picture.id, clip.id], newestFirst: [picture, clip], isRunning: false) == nil)
    #expect(ResultCompare.of(selected: [picture.id, other.id], newestFirst: [picture, other], isRunning: true) == nil)
  }

  @Test func aPictureThatLeftTheStripEndsTheComparison() {
    let (a, b) = (result(), result())
    #expect(ResultCompare.of(selected: [a.id, b.id], newestFirst: [a], isRunning: false) == nil)
  }

  @Test func eachOfTheTwoHasItsLetterAndNoOtherOne() {
    let (newer, middle, older) = (result(), result(), result())
    let pair = ResultCompare.of(selected: [newer.id, older.id], newestFirst: [newer, middle, older], isRunning: false)
    #expect(pair?.letter(of: older.id) == "A")
    #expect(pair?.letter(of: newer.id) == "B")
    #expect(pair?.letter(of: middle.id) == nil)
  }

  @Test func theDividerStaysInsideTheView() {
    #expect(ResultCompare.divider(x: 250, width: 1000) == 0.25)
    #expect(ResultCompare.divider(x: -40, width: 1000) == 0)
    #expect(ResultCompare.divider(x: 1400, width: 1000) == 1)
    #expect(ResultCompare.divider(x: 10, width: 0) == 0.5)
  }

  @Test func thePanReachesTheEdgesOfBothShapes() {
    let bounds = ResultCompare.panBounds(CGSize(width: 400, height: 200), CGSize(width: 300, height: 500))
    #expect(bounds == CGSize(width: 400, height: 500))
  }

  @Test func thePictureIsReadWholeFromItsFile() throws {
    let url = try PNGImageStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent("Compare-\(UUID())"))
      .save(testImage(width: 3000, height: 1500), job: result().job, index: 0, date: .now)
    #expect(ResultCompare.fullImage(of: result(file: url)).width == 3000)
  }

  @Test func aMissingFileFallsBackToThePictureInMemory() {
    let gone = URL(fileURLWithPath: "/tmp/DTHub-gone-\(UUID()).png")
    #expect(ResultCompare.fullImage(of: result(file: gone, width: 16)).width == 16)
  }
}
