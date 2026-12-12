import CoreGraphics
import Foundation
import Testing

@testable import Refocus

/// The real depth model and the real GPU, on a real picture. Off unless `DTHUB_LIVE_REFOCUS=<picture>` is set;
/// `DTHUB_LIVE_OUT=<folder>` says where the results go (default: the temporary folder).
@MainActor
@Suite("RFLive", .enabled(if: ProcessInfo.processInfo.environment["DTHUB_LIVE_REFOCUS"] != nil))
struct RFLiveTests {
  private func state() throws -> RFState {
    let models = RFModelStore()
    try #require(models.isPresent(), "the depth model is not on this Mac")
    let renderer = RFLazyRenderer()
    let state = RFState(
      models: models,
      estimate: { try await RFDepthEstimator(modelURL: models.compiledURL).estimate($0) },
      render: { try renderer.get().render($0, coc: $1, maxRadius: $2) })
    state.refreshModelState()
    return state
  }

  private var outFolder: URL {
    URL(fileURLWithPath: ProcessInfo.processInfo.environment["DTHUB_LIVE_OUT"] ?? NSTemporaryDirectory(), isDirectory: true)
  }

  @Test func theStreetAtThreeFocusPoints() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["DTHUB_LIVE_REFOCUS"])
    let state = try state()
    let start = Date()
    state.setImage(file: URL(fileURLWithPath: path))
    await state.waitUntilIdle()
    print("LIVE depth + first render: \(Date().timeIntervalSince(start)) s")
    try #require(state.preview != nil)
    for (name, x, y) in [("woman", 0.53, 0.62), ("cat", 0.14, 0.88), ("tower", 0.235, 0.27)] {
      let t = Date()
      state.setFocus(x: x, y: y)
      await state.waitUntilIdle()
      print("LIVE \(name): re-render \(Date().timeIntervalSince(t) * 1000) ms")
      let shown = try #require(state.preview)
      let png = try #require(RFImage.png(shown))
      try png.write(to: outFolder.appendingPathComponent("refocus-\(name).png"))
    }
    state.setFocus(x: 0.53, y: 0.62)
    state.setBand(0)
    await state.waitUntilIdle()
    let shallow = try #require(state.preview)
    let shallowPNG = try #require(RFImage.png(shallow))
    try shallowPNG.write(to: outFolder.appendingPathComponent("refocus-woman-shallow.png"))
    let t = Date()
    let full = try await state.renderFullSize()
    print("LIVE full size \(state.original!.width)x\(state.original!.height): \(Date().timeIntervalSince(t)) s")
    try full.write(to: outFolder.appendingPathComponent("refocus-woman-full.png"))
  }

  @Test func aHugePictureDoesNotRunOutOfMemory() async throws {
    let state = try state()
    let width = 8192, height = 6144
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    for i in 0..<16 {
      context.setFillColor(CGColor(red: Double(i % 4) / 3, green: Double(i / 4) / 3, blue: 0.5, alpha: 1))
      context.fill(CGRect(x: (i % 4) * width / 4, y: (i / 4) * height / 4, width: width / 4, height: height / 4))
    }
    state.setImage(image: try #require(context.makeImage()), name: "huge.png")
    await state.waitUntilIdle()
    try #require(state.preview != nil)
    let t = Date()
    let png = try await state.renderFullSize()
    print("LIVE huge \(width)x\(height): \(Date().timeIntervalSince(t)) s, \(png.count / 1_000_000) MB")
    let back = try #require(RFImage.load(data: png))
    #expect(back.width == width && back.height == height)
  }

  /// `DTHUB_LIVE_PORTRAIT=<picture>`: the same refocus with and without the depth following the picture's edges.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["DTHUB_LIVE_PORTRAIT"] != nil))
  func hairWithAndWithoutTheRefinedDepth() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["DTHUB_LIVE_PORTRAIT"])
    for refined in [false, true] {
      let state = try state()
      state.refinesDepth = refined
      state.setImage(file: URL(fileURLWithPath: path))
      await state.waitUntilIdle()
      state.setFocus(x: 0.70, y: 0.46)
      state.setBand(0.03)
      await state.waitUntilIdle()
      let shown = try #require(state.preview)
      let png = try #require(RFImage.png(shown))
      try png.write(to: outFolder.appendingPathComponent("hair-\(refined ? "refined" : "plain").png"))
    }
  }
}
