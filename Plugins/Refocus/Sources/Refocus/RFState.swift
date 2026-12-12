import CoreGraphics
import DTHubPluginKit
import Foundation
import Observation

/// What the card shows and what the tools change: the picture, the depth, the focus and the depth of field, and the
/// picture made from them. The depth and the blur are made by closures, so a test needs neither the model nor the GPU.
@MainActor
@Observable
final class RFState {
  enum ModelState: Equatable {
    case missing
    case downloading(Double)
    case ready
    case damaged
  }

  /// The long side of the picture the preview works on.
  static let previewSide = 1600

  typealias Estimate = @Sendable (CGImage) async throws -> RFDepthMap
  typealias Render = @Sendable (CGImage, [Float], Float) throws -> CGImage

  private(set) var original: CGImage?
  private(set) var working: CGImage?
  private(set) var name = ""
  private(set) var preview: CGImage?
  private(set) var isWorking = false
  /// True while a full-size render is being saved: a second save is ignored, and the buttons are disabled.
  private(set) var isSaving = false
  private(set) var modelState: ModelState = .missing
  /// The point in focus, as fractions of the upright picture (0…1, from the top left).
  private(set) var focus = CGPoint(x: 0.5, y: 0.5)
  /// Half the width of the sharp zone, as a fraction of the depth range.
  private(set) var band = RFBlurPlan.defaultBand
  var notice: String?
  /// The app's folder for pictures a plug-in hands over (from the `context` message).
  var tempFolder: String?
  /// The most pixels of one band of the full-size render: a big picture is blurred in bands, so memory stays flat.
  var bandPixels = 16_000_000

  /// Whether the picture's depth is worked out (a focus or a slider move then gives a blur).
  var hasDepth: Bool { workingDepth != nil }

  let models: RFModelStore
  private let estimate: Estimate
  private let renderBlur: Render
  /// The picture's depth at the size of the working picture, made to follow the picture's edges.
  private(set) var workingDepth: RFDepthMap?
  /// Whether the depth is refined with the picture (see `RFDepthRefiner`); off only to compare.
  var refinesDepth = true
  private var depthTask: Task<Void, Never>?
  private var renderTask: Task<Void, Never>?
  private var generation = 0
  /// Counts the pictures taken in; a tool compares it before and after to know the picture was really replaced.
  private(set) var pictureNumber = 0
  /// Whether the plug-in is switched on for the job (the tools answer only then).
  var active = false

  init(models: RFModelStore, estimate: @escaping Estimate, render: @escaping Render) {
    self.models = models
    self.estimate = estimate
    self.renderBlur = render
  }

  enum Failure: Error, Equatable {
    case noPicture
    case cannotRender
  }

  func apply(context data: Data) {
    if let context = try? JSONDecoder().decode(DTHubContext.self, from: data) { tempFolder = context.tempFolder }
  }

  // MARK: The model

  func refreshModelState() {
    if case .downloading = modelState { return }
    if models.isPresent() {
      modelState = .ready
    } else if FileManager.default.fileExists(atPath: models.compiledURL.path) {
      modelState = .damaged
    } else {
      modelState = .missing
    }
  }

  /// At start: what an install cut short left behind goes, a package put in the folder by hand is compiled.
  func prepare() async {
    await models.prepareOnDisk()
    refreshModelState()
  }

  func downloadModel() async {
    if case .downloading = modelState { return }
    modelState = .downloading(0)
    notice = nil
    do {
      try await models.install { [weak self] progress in
        Task { @MainActor [weak self] in
          guard let self, case .downloading = self.modelState else { return }
          self.modelState = .downloading(progress)
        }
      }
      modelState = .missing
    } catch {
      modelState = .missing
      notice = L.format(.downloadFailed, "\(error)")
    }
    refreshModelState()
  }

  // MARK: Getting a picture

  func setImage(data: Data, name: String) {
    guard requireModel() else { return }
    guard let image = RFImage.load(data: data) else { return unreadable() }
    accept(image, name: name)
  }

  func setImage(file: URL) {
    guard requireModel() else { return }
    guard let image = RFImage.load(file: file) else { return unreadable() }
    accept(image, name: file.lastPathComponent)
  }

  func setImage(image: CGImage, name: String) {
    guard requireModel() else { return }
    guard let image = RFImage.rgb(image) else { return unreadable() }
    accept(image, name: name)
  }

  func dropHadNoPicture() {
    notice = L.text(.noPicture)
  }

  private func requireModel() -> Bool {
    refreshModelState()
    switch modelState {
    case .ready: return true
    case .damaged: notice = L.text(.modelDamaged)
    default: notice = L.text(.modelMissing)
    }
    return false
  }

  private func unreadable() {
    notice = L.text(.unreadableImage)
  }

  private func accept(_ image: CGImage, name: String) {
    guard let small = RFImage.resized(image, longSide: Self.previewSide) else { return unreadable() }
    depthTask?.cancel()
    generation += 1
    pictureNumber += 1
    let mine = pictureNumber
    original = image
    working = small
    self.name = name
    preview = nil
    workingDepth = nil
    focus = CGPoint(x: 0.5, y: 0.5)
    notice = nil
    isWorking = true
    let estimate = estimate
    depthTask = Task { [weak self] in
      do {
        let map = try await estimate(small)
        guard let self, self.pictureNumber == mine, !Task.isCancelled else { return }
        let refines = self.refinesDepth
        let depth = await Task.detached(priority: .userInitiated) { () -> RFDepthMap in
          let resampled = RFImage.resample(map, toWidth: small.width, height: small.height)
          guard refines, let guide = RFDepthRefiner.luma(of: small) else { return resampled }
          return RFDepthRefiner.refine(
            resampled, guide: guide, radius: RFDepthRefiner.radius(forLongSide: max(small.width, small.height)),
            epsilon: RFDepthRefiner.epsilon)
        }.value
        guard self.pictureNumber == mine, !Task.isCancelled else { return }
        self.workingDepth = depth
        self.isWorking = false
        self.scheduleRender()
      } catch {
        guard let self, self.pictureNumber == mine else { return }
        self.isWorking = false
        self.notice = "\(error)"
      }
    }
  }

  // MARK: The two controls

  func setFocus(x: Double, y: Double) {
    focus = CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    scheduleRender()
  }

  func setBand(_ value: Float) {
    band = min(max(value, 0), RFBlurPlan.maxBand)
    scheduleRender()
  }

  // MARK: The blur

  /// Asks for a new preview. Renders go one after the other and a request already superseded is skipped, so moving the
  /// slider fast costs one render, not one for every position.
  private func scheduleRender() {
    guard let working, let depth = workingDepth else { return }
    generation += 1
    let mine = generation
    let focus = focus, band = band, render = renderBlur
    let previous = renderTask
    renderTask = Task { [weak self] in
      await previous?.value
      guard let self, self.generation == mine else { return }
      let result = await Task.detached(priority: .userInitiated) { () -> CGImage? in
        let x = Int((focus.x * Double(depth.width - 1)).rounded())
        let y = Int((focus.y * Double(depth.height - 1)).rounded())
        let radius = RFBlurPlan.maxRadius(forLongSide: max(working.width, working.height))
        let coc = RFBlurPlan.circleOfConfusion(
          depth, focusNearness: RFBlurPlan.focusNearness(depth, x: x, y: y), band: band, maxRadius: radius)
        return try? render(working, coc, radius)
      }.value
      guard self.generation == mine else { return }
      guard let result else {
        self.notice = L.text(.renderFailed)
        return
      }
      self.preview = result
    }
  }

  /// Waits for the depth and the last preview (tests, and the tools that answer when it is done).
  func waitUntilIdle() async {
    await depthTask?.value
    while true {
      let task = renderTask
      await task?.value
      if renderTask == task { break }
    }
  }

  // MARK: Full size and saving

  /// The picture at its own size with the blur of the preview, as a PNG. The radii are worked out on the small picture
  /// and expanded band by band, each band blurred with enough rows around it for the blur to reach across the join.
  func renderFullSize() async throws -> Data {
    guard let original, let working, let depth = workingDepth else { throw Failure.noPicture }
    let focus = focus, band = band, render = renderBlur, bandPixels = max(bandPixels, 1)
    return try await Task.detached(priority: .userInitiated) {
      let width = original.width, height = original.height
      let x = Int((focus.x * Double(depth.width - 1)).rounded()), y = Int((focus.y * Double(depth.height - 1)).rounded())
      let smallRadius = RFBlurPlan.maxRadius(forLongSide: max(working.width, working.height))
      let small = RFBlurPlan.circleOfConfusion(
        depth, focusNearness: RFBlurPlan.focusNearness(depth, x: x, y: y), band: band, maxRadius: smallRadius)
      let fullRadius = RFBlurPlan.maxRadius(forLongSide: max(width, height))
      let scale = Float(width) / Float(working.width)
      let overlap = Int(fullRadius.rounded(.up))
      let rowsPerBand = max(1, bandPixels / width)
      var output = [UInt8](repeating: 255, count: width * height * 4)
      var top = 0
      while top < height {
        try Task.checkCancellation()
        let bottom = min(top + rowsPerBand, height)
        let from = max(top - overlap, 0), to = min(bottom + overlap, height)
        guard let slice = original.cropping(to: CGRect(x: 0, y: from, width: width, height: to - from)) else {
          throw Failure.cannotRender
        }
        let radii = RFBlurPlan.expand(
          small, width: depth.width, height: depth.height, toWidth: width, toHeight: height, rows: from..<to,
          radiusScale: scale)
        let blurred = try render(slice, radii, fullRadius)
        guard blurred.width == width, blurred.height == to - from,
          let bytes = RFImage.rgbaBytes(blurred)
        else { throw Failure.cannotRender }
        let offset = (top - from) * width * 4
        output.replaceSubrange(top * width * 4..<bottom * width * 4, with: bytes[offset..<offset + (bottom - top) * width * 4])
        top = bottom
      }
      guard let image = RFImage.image(rgba: output, width: width, height: height), let png = RFImage.png(image) else {
        throw Failure.cannotRender
      }
      return png
    }.value
  }

  @discardableResult
  func saveToResults(contribute: ([String: Any]) async -> [String: Any]?) async -> Bool {
    guard let tempFolder else {
      notice = L.text(.noFolder)
      return false
    }
    // One file name is used for the hand-over, so two saves at once would write over each other.
    guard !isSaving else { return false }
    isSaving = true
    defer { isSaving = false }
    do {
      let png = try await renderFullSize()
      let url = URL(fileURLWithPath: tempFolder).appendingPathComponent("refocus-result.png")
      try png.write(to: url)
      let description = L.format(
        .resultDescription, Int((focus.x * 100).rounded()), Int((focus.y * 100).rounded()),
        Int((Double(band) / Double(RFBlurPlan.maxBand) * 100).rounded()))
      let message: [String: Any] = ["result": ["path": url.path, "name": "Refocus", "description": description]]
      guard let answer = await contribute(message) else {
        notice = L.text(.notAnswered)
        return false
      }
      if let problems = answer["problems"] as? [String], let first = problems.first {
        notice = L.format(.resultNotAdded, first)
        return false
      }
      notice = L.text(.addedToResults)
      return true
    } catch {
      notice = L.format(.saveFailed, "\(error)")
      return false
    }
  }

  @discardableResult
  func saveToDesktop(in folder: URL = RFSaver.desktopFolder) async -> Bool {
    guard !isSaving else { return false }
    isSaving = true
    defer { isSaving = false }
    do {
      let png = try await renderFullSize()
      let url = try RFSaver.saveToDesktop(png, in: folder)
      notice = L.format(.savedDesktop, url.lastPathComponent)
      return true
    } catch {
      notice = L.format(.saveFailed, "\(error)")
      return false
    }
  }
}
