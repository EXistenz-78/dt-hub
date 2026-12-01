import Foundation
import Testing

@testable import HubKit

struct TiledSizesTests {
  func parameters(_ width: Int, _ height: Int, tiled: Bool) -> GenerationParameters {
    var parameters = GenerationParameters(width: width, height: height)
    parameters.advanced.tiledDiffusion = tiled
    return parameters
  }

  @Test func theLargeSizesAreAlwaysAllowed() {
    #expect(parameters(1024, 1024, tiled: false).sizeLimit == 8192)
    #expect(parameters(1024, 1024, tiled: true).sizeLimit == 8192)
    #expect(GenerationParameters.default.highRes)
    #expect(GenerationParameters.tiledSizeRange == 64...8192)
  }

  @Test func snapStopsAtTheLimitItIsGiven() {
    #expect(GenerationParameters.snap(5000) == 2048)
    #expect(GenerationParameters.snap(5000, limit: 8192) == 4992)
    #expect(GenerationParameters.snap(9000, limit: 8192) == 8192)
    #expect(GenerationParameters.snap(10, limit: 8192) == 64)
  }

  @Test func clampedKeepsWhatTheLimitAllows() {
    let big = parameters(4096, 3000, tiled: false).clamped()
    #expect(big.width == 4096 && big.height == 3008)
    let huge = parameters(9999, 20_000, tiled: false).clamped()
    #expect(huge.width == 8192 && huge.height == 8192)
  }

  @Test func aLockedRatioAndTheRatioPresetsReachTheLimit() {
    var locked = parameters(4096, 2048, tiled: false)
    locked.setWidth(6000, keepingRatio: 2)
    #expect(locked.height == 3008)
    var preset = parameters(8192, 8192, tiled: false)
    preset.apply(AspectRatio(width: 16, height: 9))
    #expect(preset.width == 8192 && preset.height == 4608)
  }

  @Test func turningTheTiledDiffusionOnOrOffLeavesTheSizeAlone() {
    var parameters = parameters(4096, 2048, tiled: true)
    parameters.setTiledDiffusion(false)
    #expect(parameters.advanced.tiledDiffusion == false)
    #expect(parameters.width == 4096 && parameters.height == 2048)
    parameters.setTiledDiffusion(true)
    #expect(parameters.width == 4096 && parameters.height == 2048)
  }

  /// The old HiRes switch is still read (presets, plug-ins, agents), and no longer limits anything.
  @Test func aSavedSessionWithHiResOffKeepsItsBigSize() throws {
    let saved = Data(#"{"width": 4096, "height": 2048, "highRes": false}"#.utf8)
    let read = try JSONDecoder().decode(GenerationParameters.self, from: saved).clamped()
    #expect(read.width == 4096 && read.height == 2048)
    var off = read
    off.highRes = false
    #expect(off.sizeLimit == 8192)
  }
}
