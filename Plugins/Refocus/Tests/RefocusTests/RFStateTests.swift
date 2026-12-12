import CoreGraphics
import Foundation
import Testing

@testable import Refocus

@MainActor
@Suite("RFState")
struct RFStateTests {
  private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("rfs-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// A model store that says the model is on the disk (or not): nothing is opened.
  private func models(present: Bool, in folder: URL, downloader: any RFFileDownloading = RFDownloader()) throws -> RFModelStore {
    let store = RFModelStore(folder: folder, downloader: downloader, compile: { $0 }, validate: { _ in true })
    if present { try FileManager.default.createDirectory(at: store.compiledURL, withIntermediateDirectories: true) }
    return store
  }

  final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var _estimates = 0
    private var _renders = 0
    var estimates: Int { lock.withLock { _estimates } }
    var renders: Int { lock.withLock { _renders } }
    func estimated() { lock.withLock { _estimates += 1 } }
    /// The number of this render, 1 for the first.
    func rendered() -> Int { lock.withLock { _renders += 1; return _renders } }
  }

  private func state(_ counter: Counter, present: Bool = true, folder: URL? = nil) throws -> RFState {
    let place = try folder ?? self.folder()
    let state = RFState(
      models: try models(present: present, in: place),
      estimate: { image in
        counter.estimated()
        var near = [Float](repeating: 0, count: 8 * 6)
        for y in 0..<6 { for x in 0..<8 { near[y * 8 + x] = Float(x) / 7 } }
        return RFDepthMap(width: 8, height: 6, near: near)
      },
      render: { image, coc, radius in
        let n = counter.rendered()
        return RFTestImage.make(width: 1, height: 1) { _, _ in (UInt8(n), 0, 0) }.0
      })
    state.refreshModelState()
    return state
  }

  private func picture(width: Int = 300, height: Int = 200) -> Data {
    RFImageTests.png(width: width, height: height, orientation: 1)
  }

  /// A flat picture made without visiting every pixel (the debug build is slow at that).
  private func flatPicture(width: Int, height: Int) -> Data {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.7, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return RFImage.png(context.makeImage()!)!
  }

  @Test func aPictureGetsItsDepthOnceWhateverTheFocusDoes() async throws {
    let counter = Counter()
    let state = try state(counter)
    state.setImage(data: picture(), name: "a.png")
    await state.waitUntilIdle()
    state.setFocus(x: 0.1, y: 0.1)
    state.setFocus(x: 0.5, y: 0.5)
    state.setFocus(x: 0.9, y: 0.9)
    await state.waitUntilIdle()
    #expect(counter.estimates == 1)
    let last = try #require(state.preview)
    let red = RFTestImage.bytes(of: last)[0]
    #expect(Int(red) == counter.renders, "the picture on the card is the last render that was asked for")
  }

  @Test func somethingThatIsNotAPictureLeavesTheStateAsItWas() async throws {
    let counter = Counter()
    let state = try state(counter)
    state.setImage(data: picture(width: 120, height: 80), name: "ok.png")
    await state.waitUntilIdle()
    let before = state.original
    state.setImage(data: Data("not a picture".utf8), name: "x.txt")
    #expect(state.notice != nil)
    #expect(state.original === before)
    state.dropHadNoPicture()
    #expect(state.notice != nil)
  }

  @Test func aDropWithoutTheModelKeepsTheStateAndSaysSo() throws {
    let counter = Counter()
    let state = try state(counter, present: false)
    #expect(state.modelState == .missing)
    state.setImage(data: picture(), name: "a.png")
    #expect(state.original == nil)
    #expect(state.notice != nil)
    #expect(counter.estimates == 0)
  }

  @Test func theFocusAndTheBandStayInTheirRange() throws {
    let state = try state(Counter())
    state.setFocus(x: -3, y: 7)
    #expect(state.focus == CGPoint(x: 0, y: 1))
    state.setBand(5)
    #expect(state.band == RFBlurPlan.maxBand)
    state.setBand(-1)
    #expect(state.band == 0)
  }

  @Test func aNewPictureResetsTheFocusToTheCentre() async throws {
    let state = try state(Counter())
    state.setImage(data: picture(), name: "a.png")
    state.setFocus(x: 0.2, y: 0.8)
    state.setImage(data: picture(width: 90, height: 60), name: "b.png")
    #expect(state.focus == CGPoint(x: 0.5, y: 0.5))
    await state.waitUntilIdle()
  }

  @Test func aLargePictureIsWorkedOnAtTheLimit() async throws {
    let state = try state(Counter())
    state.setImage(data: flatPicture(width: 3200, height: 1600), name: "big.png")
    await state.waitUntilIdle()
    let working = try #require(state.working)
    #expect(working.width == RFState.previewSide && working.height == RFState.previewSide / 2)
    #expect(state.original?.width == 3200)
  }

  @Test func theModelStateFollowsTheDisk() throws {
    let place = try folder()
    #expect(try state(Counter(), present: false, folder: place).modelState == .missing)
    let ready = try state(Counter(), present: true, folder: place)
    #expect(ready.modelState == .ready)
  }
}
