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
    private var _moge = 0
    var estimates: Int { lock.withLock { _estimates } }
    var renders: Int { lock.withLock { _renders } }
    var mogeEstimates: Int { lock.withLock { _moge } }
    func estimatedMoGe() { lock.withLock { _moge += 1 } }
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
      render: { image, coc, radius, _ in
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

  @Test func theFocusStaysInsideThePicture() throws {
    let state = try state(Counter())
    state.setFocus(x: -3, y: 7)
    #expect(state.focus == CGPoint(x: 0, y: 1))
  }

  // MARK: The two curves

  /// A state that records the levels and radii of its renders. The depth grows to the right, from 0 to 1.
  private func curved(
    _ seen: LockedValue<[(levels: [UInt8], radii: [Float])]>,
    optical: LockedValue<[(width: Int, height: Int, optics: RFOptics)]> = LockedValue([])
  ) async throws -> RFState {
    let state = RFState(
      models: try models(present: true, in: try folder()),
      estimate: { _ in
        var near = [Float](repeating: 0, count: 80 * 60)
        for y in 0..<60 { for x in 0..<80 { near[y * 80 + x] = Float(x) / 79 } }
        return RFDepthMap(width: 80, height: 60, near: near)
      },
      render: { image, levels, radii, optics in
        seen.update { $0.append((levels, radii)) }
        optical.update { $0.append((image.width, image.height, optics)) }
        return image
      })
    state.refreshModelState()
    state.setImage(data: picture(width: 80, height: 60), name: "a.png")
    await state.waitUntilIdle()
    return state
  }

  @Test func theBlurCurveSlidesWithTheLevelInFocus() async throws {
    let seen = LockedValue<[(levels: [UInt8], radii: [Float])]>([])
    let state = try await curved(seen)
    // The ramp's middle is level 51: DA3's depth is put on a log scale first.
    let middle = try #require(state.focusLevel)
    #expect((48...53).contains(middle))
    #expect(seen.value.last?.radii[middle] == 0)
    state.setFocus(x: 0.05, y: 0.5)
    await state.waitUntilIdle()
    let left = try #require(state.focusLevel)
    #expect(left < 24)
    #expect(seen.value.last?.radii[left] == 0 && (seen.value.last?.radii[middle] ?? 0) > 0.5, "an 80 px picture blurs by 0.8 px at most")
  }

  @Test func aNewBlurCurveIsRenderedAndCanBeReset() async throws {
    let seen = LockedValue<[(levels: [UInt8], radii: [Float])]>([])
    let state = try await curved(seen)
    state.setBlurCurve(RFCurve([(-63, 0), (63, 0)]))
    await state.waitUntilIdle()
    #expect(seen.value.last?.radii.allSatisfy { $0 == 0 } == true)
    state.resetBlurCurve()
    await state.waitUntilIdle()
    #expect(state.blurCurve == .defaultBlur && (seen.value.last?.radii.max() ?? 0) > 0)
  }

  @Test func theDepthCurveIsAppliedOnlyWhenBackInRefocus() async throws {
    let seen = LockedValue<[(levels: [UInt8], radii: [Float])]>([])
    let state = try await curved(seen)
    state.setMode(.depthMap)
    let before = seen.value.count
    let grey = try #require(state.depthImage)
    state.setDepthCurve(RFCurve([(0, 1), (1, 0)]))
    await state.waitUntilIdle()
    #expect(seen.value.count == before, "nothing is blurred while the map is being shaped")
    let turned = try #require(state.depthImage)
    #expect(RFTestImage.bytes(of: grey)[0] < 20 && RFTestImage.bytes(of: turned)[0] > 235, "the map shows the curve")
    state.setMode(.refocus)
    await state.waitUntilIdle()
    #expect(seen.value.count == before + 1)
    #expect(seen.value.last?.levels.first == 63, "the levels are cut again from the shaped map")
  }

  @Test func eachDepthModelKeepsItsOwnCurve() async throws {
    let counter = Counter()
    let state = try twoModels(mogePresent: true, counter: counter)
    let turned = RFCurve([(0, 1), (1, 0)])
    state.setDepthCurve(turned)
    state.setDepthSource(.moge)
    #expect(state.depthCurve == .identity)
    state.setDepthSource(.depthAnything)
    #expect(state.depthCurve == turned)
  }

  @Test func theCurvesAreToldSoTheyCanBeKept() async throws {
    let state = try state(Counter())
    var told: [(depth: [RFDepthSource: RFCurve], blur: RFCurve)] = []
    state.onCurvesChange = { told.append(($0, $1)) }
    state.setBlurCurve(.identity)
    state.setDepthCurve(RFCurve([(0, 0.2), (1, 1)]))
    #expect(told.count == 2 && told.last?.blur == .identity && told.last?.depth[.depthAnything]?.value(0) == 0.2)
  }

  @Test func theHistogramHoldsTheShapeOfTheDepth() async throws {
    let seen = LockedValue<[(levels: [UInt8], radii: [Float])]>([])
    let state = try await curved(seen)
    #expect(state.histogram.count == 64 && state.histogram.max() == 1 && state.histogram.allSatisfy { $0 >= 0 })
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

  // MARK: Full size and saving

  /// A state whose blur returns its input unchanged and records what it was asked.
  private func recording(_ calls: LockedValue<[(width: Int, height: Int, radius: Float)]>) throws -> RFState {
    let state = RFState(
      models: try models(present: true, in: try folder()),
      estimate: { _ in
        var near = [Float](repeating: 0, count: 8 * 6)
        for y in 0..<6 { for x in 0..<8 { near[y * 8 + x] = Float(x) / 7 } }
        return RFDepthMap(width: 8, height: 6, near: near)
      },
      render: { image, coc, radius, _ in
        calls.update { $0.append((image.width, image.height, radius.max() ?? 0)) }
        return image
      })
    state.refreshModelState()
    return state
  }

  private func flatImage(width: Int, height: Int) -> CGImage {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.7, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
  }

  @Test func theFullSizeRenderHasTheSizeOfTheOriginalAndTheScaledRadius() async throws {
    let calls = LockedValue<[(width: Int, height: Int, radius: Float)]>([])
    let state = try recording(calls)
    state.setImage(image: flatImage(width: 2000, height: 1200), name: "a.png")
    await state.waitUntilIdle()
    calls.set([])
    let png = try await state.renderFullSize()
    let back = try #require(RFImage.load(data: png))
    #expect(back.width == 2000 && back.height == 1200)
    #expect(calls.value.allSatisfy { abs($0.radius - 20) < 1e-4 }, "16 px at 1600 is 20 px at 2000")
  }

  @Test func aLargePictureIsRenderedInBandsThatCoverItAllWithAnOverlap() async throws {
    let calls = LockedValue<[(width: Int, height: Int, radius: Float)]>([])
    let state = try recording(calls)
    state.bandPixels = 600_000
    state.setImage(image: flatImage(width: 2000, height: 1200), name: "big.png")
    await state.waitUntilIdle()
    calls.set([])
    let png = try await state.renderFullSize()
    #expect(calls.value.count >= 4, "2.4 Mpixel in bands of about 0.6 Mpixel")
    let overlap = Int((RFBlurPlan.maxRadius(forLongSide: 2000) + 0.5).rounded(.up))
    #expect(calls.value.allSatisfy { $0.width * $0.height <= 600_000 + 2 * overlap * 2000 })
    #expect(RFImage.load(data: png)?.height == 1200)
  }

  @Test func renderingWithoutAPictureThrows() async throws {
    let state = try recording(LockedValue([]))
    await #expect(throws: RFState.Failure.self) { try await state.renderFullSize() }
  }

  @Test func theResultGoesToTheAppAsAResultFile() async throws {
    let calls = LockedValue<[(width: Int, height: Int, radius: Float)]>([])
    let state = try recording(calls)
    let place = try folder()
    defer { try? FileManager.default.removeItem(at: place) }
    state.tempFolder = place.path
    state.setImage(image: flatImage(width: 64, height: 48), name: "a.png")
    await state.waitUntilIdle()
    var sent: [String: Any]?
    await state.saveToResults { message in
      sent = message
      return [:]
    }
    let result = try #require(sent?["result"] as? [String: Any])
    #expect(result["name"] as? String == "Refocus")
    let path = try #require(result["path"] as? String)
    #expect(FileManager.default.fileExists(atPath: path) && path.hasPrefix(place.path))
    #expect((result["description"] as? String)?.isEmpty == false)
    #expect(state.notice == L.text(.addedToResults))
  }

  @Test func aProblemFromTheAppBecomesTheNotice() async throws {
    let state = try recording(LockedValue([]))
    let place = try folder()
    defer { try? FileManager.default.removeItem(at: place) }
    state.tempFolder = place.path
    state.setImage(image: flatImage(width: 64, height: 48), name: "a.png")
    await state.waitUntilIdle()
    await state.saveToResults { _ in ["problems": ["no room"]] }
    #expect(state.notice?.contains("no room") == true)
    await state.saveToResults { _ in nil }
    #expect(state.notice == L.text(.notAnswered))
  }

  @Test func theDesktopCopyIsWrittenAndAnnounced() async throws {
    let state = try recording(LockedValue([]))
    let place = try folder()
    defer { try? FileManager.default.removeItem(at: place) }
    state.setImage(image: flatImage(width: 64, height: 48), name: "a.png")
    await state.waitUntilIdle()
    await state.saveToDesktop(in: place)
    let files = try FileManager.default.contentsOfDirectory(atPath: place.path)
    #expect(files == ["Refocus 001.png"])
    #expect(state.notice?.contains("Refocus 001.png") == true)
  }

  @Test func aBlurThatFailsLeavesANotice() async throws {
    struct Boom: Error {}
    let state = RFState(
      models: try models(present: true, in: try folder()),
      estimate: { _ in RFDepthMap(width: 4, height: 4, near: (0..<16).map { Float($0) / 15 }) },
      render: { _, _, _, _ in throw Boom() })
    state.refreshModelState()
    state.setImage(data: picture(), name: "a.png")
    await state.waitUntilIdle()
    #expect(state.preview == nil)
    #expect(state.notice == L.text(.renderFailed))
  }

  @Test func aSecondSaveWhileOneIsRunningIsIgnored() async throws {
    let state = try recording(LockedValue([]))
    let place = try folder()
    defer { try? FileManager.default.removeItem(at: place) }
    state.tempFolder = place.path
    state.setImage(image: flatImage(width: 64, height: 48), name: "a.png")
    await state.waitUntilIdle()
    let count = LockedValue(0)
    async let first = state.saveToResults { _ in
      count.update { $0 += 1 }
      try? await Task.sleep(for: .milliseconds(300))
      return [:]
    }
    try await Task.sleep(for: .milliseconds(50))
    let second = await state.saveToResults { _ in
      count.update { $0 += 1 }
      return [:]
    }
    #expect(second == false, "a double click does not start a second save")
    #expect(await first == true)
    #expect(count.value == 1, "the app got one result, from one render")
    #expect(!state.isSaving)
    // After the first one is over, saving works again.
    #expect(await state.saveToResults { _ in [:] } == true)
  }

  /// The depth is the model's own, brought to the size of the picture: an edge of the picture does not move it (a filter
  /// that made it follow the edges left a soft, grainy fringe round everything near).
  @Test func theDepthIsTheModelsOwnWhateverThePictureShows() async throws {
    let context = CGContext(
      data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(gray: 0.1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 150, height: 200))
    context.setFillColor(CGColor(gray: 0.9, alpha: 1))
    context.fill(CGRect(x: 150, y: 0, width: 150, height: 200))
    var near = [Float](repeating: 0, count: 150 * 100)
    for y in 0..<100 { for x in 76..<150 { near[y * 150 + x] = 1 } }
    let model = RFDepthMap(width: 150, height: 100, near: near)
    let state = RFState(
      models: try models(present: true, in: try folder()), estimate: { _ in model }, render: { image, _, _, _ in image })
    state.refreshModelState()
    state.setImage(data: RFImage.png(context.makeImage()!)!, name: "edge.png")
    await state.waitUntilIdle()
    let depth = try #require(state.workingDepth)
    let expected = RFImage.resample(model.logStretched(strength: 30), toWidth: 300, height: 200)
    #expect(depth.near == expected.near)
  }

  // MARK: The lens

  @Test func theLensIsUsedByTheRenderAndKept() async throws {
    let seen = LockedValue<[(levels: [UInt8], radii: [Float])]>([])
    let optical = LockedValue<[(width: Int, height: Int, optics: RFOptics)]>([])
    let state = try await curved(seen, optical: optical)
    var told: [RFLens] = []
    state.onLensChange = { told.append($0) }
    #expect(state.lens == RFLens())
    let before = seen.value.last?.radii.max() ?? 0
    let lens = RFLens(maxBlur: 48, blades: 7, catEye: 0.5, highlights: 0.25)
    state.setLens(lens)
    await state.waitUntilIdle()
    #expect(told == [lens] && optical.value.last?.optics == RFOptics(lens: lens))
    #expect(abs((seen.value.last?.radii.max() ?? 0) - 3 * before) < 0.5, "48 px is three times 16")
    state.resetLens()
    await state.waitUntilIdle()
    #expect(state.lens == RFLens())
  }

  @Test func aLensChangedOnTheDepthMapIsRenderedOnTheWayBack() async throws {
    let seen = LockedValue<[(levels: [UInt8], radii: [Float])]>([])
    let state = try await curved(seen)
    state.setMode(.depthMap)
    let renders = seen.value.count
    state.setLens(RFLens(blades: 6))
    await state.waitUntilIdle()
    #expect(seen.value.count == renders && state.previewIsStale)
    state.setMode(.refocus)
    await state.waitUntilIdle()
    #expect(seen.value.count == renders + 1)
  }

  /// Each band says where it lies in the frame, and overlaps the next by the lens's largest radius.
  @Test func theBandsOfAFullSizeRenderKnowTheirPlace() async throws {
    let calls = LockedValue<[(width: Int, height: Int, optics: RFOptics)]>([])
    let state = try await curved(LockedValue([]), optical: calls)
    state.setImage(image: flatImage(width: 2000, height: 1200), name: "big.png")
    await state.waitUntilIdle()
    let lens = RFLens(maxBlur: 64, catEye: 1)
    state.setLens(lens)
    await state.waitUntilIdle()
    state.bandPixels = 600_000
    calls.set([])
    _ = try await state.renderFullSize()
    #expect(calls.value.count >= 4)
    let overlap = Int((RFBlurPlan.maxRadius(forLongSide: 2000, lens: lens) + 0.5).rounded(.up))
    #expect(overlap == 81)
    var top = 0
    for call in calls.value {
      #expect(call.optics.lens == lens && call.optics.frameWidth == 2000 && call.optics.frameHeight == 1200)
      #expect(call.optics.originY == max(top - overlap, 0))
      top += 300
    }
  }

  // MARK: The depth model to use

  /// A state with both depth models. Depth Anything's map grows to the right, MoGe's grows downwards, so the picture's
  /// depth tells which of the two was used.
  private func twoModels(mogePresent: Bool, counter: Counter) throws -> RFState {
    let place = try folder()
    let da = try models(present: true, in: place.appendingPathComponent("da"))
    let mg = try models(present: mogePresent, in: place.appendingPathComponent("moge"))
    let state = RFState(
      models: da,
      estimate: { _ in
        counter.estimated()
        var near = [Float](repeating: 0, count: 8 * 6)
        for y in 0..<6 { for x in 0..<8 { near[y * 8 + x] = Float(x) / 7 } }
        return RFDepthMap(width: 8, height: 6, near: near)
      },
      render: { image, _, _, _ in image },
      mogeModels: mg,
      estimateMoGe: { _ in
        counter.estimatedMoGe()
        var near = [Float](repeating: 0, count: 8 * 6)
        for y in 0..<6 { for x in 0..<8 { near[y * 8 + x] = Float(y) / 5 } }
        return RFDepthMap(width: 8, height: 6, near: near)
      })
    state.refreshModelState()
    return state
  }

  /// Whether the depth changes more across the picture than down it (Depth Anything's fake map does, MoGe's does not).
  private func growsToTheRight(_ state: RFState) throws -> Bool {
    let depth = try #require(state.workingDepth)
    func at(_ x: Int, _ y: Int) -> Float { depth.near[y * depth.width + x] }
    let across = abs(at(depth.width - 5, depth.height / 2) - at(4, depth.height / 2))
    let down = abs(at(depth.width / 2, depth.height - 5) - at(depth.width / 2, 4))
    return across > down
  }

  @Test func depthAnythingIsTheDefaultSource() async throws {
    let counter = Counter()
    let state = try twoModels(mogePresent: true, counter: counter)
    #expect(state.depthSource == .depthAnything)
    state.setImage(data: picture(), name: "a.png")
    await state.waitUntilIdle()
    #expect(counter.estimates == 1 && counter.mogeEstimates == 0)
    #expect(try growsToTheRight(state))
  }

  @Test func switchingToMoGeComputesItsDepthOnceAndKeepsBoth() async throws {
    let counter = Counter()
    let state = try twoModels(mogePresent: true, counter: counter)
    state.setImage(data: picture(), name: "a.png")
    await state.waitUntilIdle()
    state.setDepthSource(.moge)
    await state.waitUntilIdle()
    #expect(counter.mogeEstimates == 1)
    #expect(!(try growsToTheRight(state)), "now it is MoGe's depth")
    state.setDepthSource(.depthAnything)
    state.setDepthSource(.moge)
    state.setDepthSource(.depthAnything)
    await state.waitUntilIdle()
    #expect(counter.estimates == 1 && counter.mogeEstimates == 1, "nothing is worked out twice")
    #expect(try growsToTheRight(state))
    #expect(state.preview != nil)
  }

  @Test func aNewPictureUsesTheChosenSource() async throws {
    let counter = Counter()
    let state = try twoModels(mogePresent: true, counter: counter)
    state.setDepthSource(.moge)
    state.setImage(data: picture(), name: "a.png")
    await state.waitUntilIdle()
    #expect(counter.estimates == 0 && counter.mogeEstimates == 1)
    state.setImage(data: picture(width: 90, height: 60), name: "b.png")
    await state.waitUntilIdle()
    #expect(counter.estimates == 0 && counter.mogeEstimates == 2, "a new picture needs a new depth")
  }

  @Test func aSourceWhoseModelIsMissingKeepsThePictureAndSaysSo() async throws {
    let counter = Counter()
    let state = try twoModels(mogePresent: false, counter: counter)
    state.setImage(data: picture(), name: "a.png")
    await state.waitUntilIdle()
    let before = state.preview
    state.setDepthSource(.moge)
    #expect(state.depthSource == .moge && state.modelState == .missing)
    #expect(state.notice == L.text(.modelMissing))
    #expect(counter.mogeEstimates == 0)
    #expect(state.preview === before, "the picture keeps the depth it has")
    #expect(state.original != nil)
    state.setDepthSource(.depthAnything)
    #expect(state.modelState == .ready)
  }

  @Test func aDropWithTheChosenModelMissingIsRefusedEvenIfTheOtherIsThere() throws {
    let counter = Counter()
    let state = try twoModels(mogePresent: false, counter: counter)
    state.setDepthSource(.moge)
    state.setImage(data: picture(), name: "a.png")
    #expect(state.original == nil)
    #expect(state.notice == L.text(.modelMissing))
  }

  @Test func theModelFoundLaterIsUsedWhenTheSourceIsChosenAgain() async throws {
    let counter = Counter()
    let place = try folder()
    let mg = try models(present: false, in: place.appendingPathComponent("moge"))
    let state = RFState(
      models: try models(present: true, in: place.appendingPathComponent("da")),
      estimate: { _ in RFDepthMap(width: 4, height: 4, near: (0..<16).map { Float($0) / 15 }) },
      render: { image, _, _, _ in image }, mogeModels: mg,
      estimateMoGe: { _ in
        counter.estimatedMoGe()
        return RFDepthMap(width: 4, height: 4, near: (0..<16).map { Float(15 - $0) / 15 })
      })
    state.refreshModelState()
    state.setImage(data: picture(), name: "a.png")
    await state.waitUntilIdle()
    state.setDepthSource(.moge)
    #expect(counter.mogeEstimates == 0)
    try FileManager.default.createDirectory(at: mg.compiledURL, withIntermediateDirectories: true)
    state.setDepthSource(.moge)
    await state.waitUntilIdle()
    #expect(counter.mogeEstimates == 1)
  }
}
