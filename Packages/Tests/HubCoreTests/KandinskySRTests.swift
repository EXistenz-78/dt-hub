import HubKit
import Testing

@testable import HubCore

struct KandinskySRTests {
  @Test func timestepTables() {
    #expect(KandinskySR.family == "kandinsky_sr")
    #expect(KandinskySR.defaultCreativity == 4)
    #expect(KandinskySR.timestep(creativity: 4, factor: .x1) == 0.05)
    #expect(KandinskySR.timestep(creativity: 4, factor: .x2) == 0.15)
    #expect(KandinskySR.timestep(creativity: 4, factor: .x4) == 0.244)
    #expect(KandinskySR.timestep(creativity: 0, factor: .x1) == 0.005)
    #expect(KandinskySR.timestep(creativity: 0, factor: .x2) == 0.07)
    #expect(KandinskySR.timestep(creativity: 0, factor: .x4) == 0.17)
    #expect(KandinskySR.timestep(creativity: 8, factor: .x1) == 0.118)
    #expect(KandinskySR.timestep(creativity: 8, factor: .x2) == 0.30)
    #expect(KandinskySR.timestep(creativity: 8, factor: .x4) == 0.38)
    #expect(KandinskySR.timestep(creativity: 12, factor: .x4) == 0.38)
    #expect(KandinskySR.timestep(creativity: -1, factor: .x1) == 0.005)
  }

  @Test func factorFromSizes() {
    #expect(KandinskySR.factor(sourceWidth: 512, sourceHeight: 512, targetWidth: 2048, targetHeight: 2048) == .x4)
    #expect(KandinskySR.factor(sourceWidth: 1024, sourceHeight: 1024, targetWidth: 2048, targetHeight: 2048) == .x2)
    #expect(KandinskySR.factor(sourceWidth: 1024, sourceHeight: 1024, targetWidth: 1024, targetHeight: 1024) == .x1)
    #expect(KandinskySR.factor(sourceWidth: 700, sourceHeight: 700, targetWidth: 2048, targetHeight: 2048) == .x4)
    #expect(KandinskySR.factor(sourceWidth: 1000, sourceHeight: 1000, targetWidth: 1300, targetHeight: 1300) == .x1)
    // Non-square: the larger of the two ratios decides (4 and 2 -> x4).
    #expect(KandinskySR.factor(sourceWidth: 512, sourceHeight: 1024, targetWidth: 2048, targetHeight: 2048) == .x4)
    // Invalid sizes fall back to x1.
    #expect(KandinskySR.factor(sourceWidth: 0, sourceHeight: 512, targetWidth: 2048, targetHeight: 2048) == .x1)
    #expect(KandinskySR.factor(sourceWidth: 512, sourceHeight: 512, targetWidth: 0, targetHeight: 2048) == .x1)
  }

  @Test func factorFallsBackToX1WithoutWindow() {
    #expect(KandinskySR.factor(window: nil, targetWidth: 2048, targetHeight: 2048) == .x1)
    let window = PluginImageWindow(x: 0, y: 0, width: 512, height: 512)
    #expect(KandinskySR.factor(window: window, targetWidth: 2048, targetHeight: 2048) == .x4)
    let empty = PluginImageWindow(x: 0, y: 0, width: 0, height: 0)
    #expect(KandinskySR.factor(window: empty, targetWidth: 2048, targetHeight: 2048) == .x1)
  }

  @Test func everyTimestepIsABakedValue() {
    let baked: [Double] = [
      0.005, 0.01, 0.015, 0.02, 0.025, 0.035, 0.05, 0.07, 0.086, 0.1, 0.118, 0.134, 0.15, 0.17, 0.18,
      0.1885, 0.207, 0.21, 0.2255, 0.244, 0.27, 0.278, 0.3, 0.312, 0.346, 0.38,
    ]
    #expect(baked.count == 26)
    var checked = 0
    for factor in KandinskySR.Factor.allCases {
      for creativity in 0...8 {
        let t = KandinskySR.timestep(creativity: creativity, factor: factor)
        #expect(baked.contains { abs($0 - t) <= 1e-6 }, "x\(factor.rawValue) creativity \(creativity): \(t)")
        checked += 1
      }
    }
    #expect(checked == 27)
  }
}
