import CoreGraphics
import Foundation
import Testing

@testable import HubCore

struct SolidColorImageTests {
  @Test func makesAPictureOfTheAskedSizeFilledWithTheColor() throws {
    let image = try #require(SolidColorImage.make(width: 128, height: 64, red: 255, green: 128, blue: 0))
    #expect(image.width == 128 && image.height == 64)
    let data = try #require(image.dataProvider?.data as Data?)
    let last = (image.height - 1) * image.bytesPerRow + (image.width - 1) * 4
    for offset in [0, last] {
      #expect(Array(data[offset..<offset + 3]) == [255, 128, 0])
    }
  }

  @Test func anEmptySizeMakesNothing() {
    #expect(SolidColorImage.make(width: 0, height: 64, red: 0, green: 0, blue: 0) == nil)
  }
}
