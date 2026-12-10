import Foundation
import Testing

@testable import Panorama360

@MainActor
@Suite("Sizes")
struct PSSizesTests {
  @Test func theLadderIsAlways2To1InStepsOf128x64FromTheMinimumToTheMaximum() {
    #expect(PSSizes.standard == PSSize(width: 2048, height: 1024))
    #expect(PSSizes.larger(PSSizes.standard) == PSSize(width: 2176, height: 1088))
    #expect(PSSizes.smaller(PSSizes.standard) == PSSize(width: 1920, height: 960))
    #expect(PSSizes.smaller(PSSizes.minimum) == nil && PSSizes.larger(PSSizes.maximum) == nil)
    #expect(PSSizes.minimum == PSSize(width: 1024, height: 512) && PSSizes.maximum == PSSize(width: 8192, height: 4096))
  }

  @Test func aSizeOffTheLadderIsNotValidAndHasNoNeighbours() {
    for bad in [PSSize(width: 2000, height: 1000), PSSize(width: 2048, height: 2048), PSSize(width: 512, height: 256), PSSize(width: 9000, height: 4500)] {
      #expect(!PSSizes.isValid(bad) && PSSizes.larger(bad) == nil && PSSizes.smaller(bad) == nil)
    }
  }

  @Test func theStateStartsAt2048x1024AndSizeUpAndDownMoveItOneStep() {
    let state = PSState(italian: false)
    #expect(state.doc.size == PSSizes.standard)
    state.sizeUp()
    #expect(state.doc.size == PSSize(width: 2176, height: 1088))
    state.sizeDown(); state.sizeDown()
    #expect(state.doc.size == PSSize(width: 1920, height: 960))
  }

  @Test func theSizeIsRememberedAndAFileWithoutItTakesTheDefault() throws {
    var doc = PanoState()
    doc.size = PSSize(width: 4096, height: 2048)
    let folder = TestImages.tempFolder()
    try doc.save(to: folder)
    #expect(PanoState.load(from: folder).size == PSSize(width: 4096, height: 2048))
    let old = Data(#"{"version":1,"stickers":[],"description":"","mode":"normal","guides":true}"#.utf8)
    #expect(try JSONDecoder().decode(PanoState.self, from: old).size == PSSizes.standard)
  }
}
