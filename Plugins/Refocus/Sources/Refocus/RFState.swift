import CoreGraphics
import DTHubPluginKit
import Foundation
import Observation

/// Which model works out the picture's depth.
enum RFDepthSource: String, CaseIterable, Sendable {
  /// Depth Anything 3 Mono Large: the default, Apache-2.0.
  case depthAnything = "depth_anything"
  /// MoGe-3 ViT-L: separates the planes of a scene better; its weights are CC BY-NC-SA 4.0, non-commercial use only.
  case moge
}

/// The two things the card does: shape the depth map, or blur the picture by it.
enum RFMode: Sendable { case depthMap, refocus }

/// What the card shows and what the tools change: the picture, the depth, the focus and the two curves, and the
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
  typealias Render = @Sendable (CGImage, [UInt8], [Float], RFOptics) throws -> CGImage

  private(set) var original: CGImage?
  private(set) var working: CGImage?
  private(set) var name = ""
  private(set) var preview: CGImage?
  private(set) var isWorking = false
  /// True while a full-size render is being saved: a second save is ignored, and the buttons are disabled.
  private(set) var isSaving = false
  /// The depth model in use (see `RFDepthSource`); the picture gets the depth of this one.
  private(set) var depthSource = RFDepthSource.depthAnything
  private var states: [RFDepthSource: ModelState] = [:]
  /// The state of the chosen model's files.
  var modelState: ModelState { states[depthSource] ?? .missing }
  func modelState(of source: RFDepthSource) -> ModelState { states[source] ?? .missing }
  /// The point in focus, as fractions of the upright picture (0…1, from the top left).
  private(set) var focus = CGPoint(x: 0.5, y: 0.5)
  private(set) var mode = RFMode.refocus
  /// How the blur grows with the distance in levels from the one in focus.
  private(set) var blurCurve = RFCurve.defaultBlur
  /// The lens the blur imitates.
  private(set) var lens = RFLens()
  /// Told when the lens changes, so the plug-in can keep it.
  var onLensChange: ((RFLens) -> Void)?
  private var depthCurves: [RFDepthSource: RFCurve] = [:]
  /// How the chosen model's depth is shaped before it is cut into levels.
  var depthCurve: RFCurve { depthCurves[activeSource ?? depthSource] ?? .identity }
  /// Told when a curve changes, so the plug-in can keep them.
  var onCurvesChange: (([RFDepthSource: RFCurve], RFCurve) -> Void)?
  /// The level in focus (0…63), once the depth is there.
  private(set) var focusLevel: Int?
  /// The depth as the curve shapes it, for the depth map view.
  private(set) var depthImage: CGImage?
  /// How often each depth appears (before the curve).
  private(set) var histogram: [Float] = []
  /// A curve changed while the map was on show: the blur is made when the user goes back to it.
  private(set) var previewIsStale = false
  var notice: String?
  /// The app's folder for pictures a plug-in hands over (from the `context` message).
  var tempFolder: String?
  /// The most pixels of one band of the full-size render: a big picture is blurred in bands, so memory stays flat.
  var bandPixels = 16_000_000

  /// Whether the picture's depth is worked out (a focus or a curve change then gives a blur).
  var hasDepth: Bool { workingDepth != nil }

  let models: RFModelStore
  let mogeModels: RFModelStore?
  private let estimate: Estimate
  private let estimateMoGe: Estimate?
  private let renderBlur: Render
  /// The picture's depth from each model that has been asked, at the size of the working picture. Switching back to a model that was used for this picture costs nothing.
  private var depths: [RFDepthSource: RFDepthMap] = [:]
  /// Whose depth the preview is made from: the chosen model's once it is there, until then the one before.
  private var activeSource: RFDepthSource?
  var workingDepth: RFDepthMap? { activeSource.flatMap { depths[$0] } }
  private var depthTask: Task<Void, Never>?
  private var renderTask: Task<Void, Never>?
  private var generation = 0
  /// Counts the pictures taken in; a tool compares it before and after to know the picture was really replaced.
  private(set) var pictureNumber = 0
  /// Told when the user (or a tool) picks another depth model, so the plug-in can remember the choice.
  var onDepthSourceChange: ((RFDepthSource) -> Void)?
  /// Whether the plug-in is switched on for the job (the tools answer only then).
  var active = false

  init(
    models: RFModelStore, estimate: @escaping Estimate, render: @escaping Render, mogeModels: RFModelStore? = nil,
    estimateMoGe: Estimate? = nil
  ) {
    self.models = models
    self.estimate = estimate
    self.renderBlur = render
    self.mogeModels = mogeModels
    self.estimateMoGe = estimateMoGe
  }

  private func store(for source: RFDepthSource) -> RFModelStore? {
    source == .depthAnything ? models : mogeModels
  }

  private func estimator(for source: RFDepthSource) -> Estimate? {
    source == .depthAnything ? estimate : estimateMoGe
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
    for source in RFDepthSource.allCases {
      if case .downloading = modelState(of: source) { continue }
      guard let store = store(for: source) else {
        states[source] = .missing
        continue
      }
      if store.isPresent() {
        states[source] = .ready
      } else if FileManager.default.fileExists(atPath: store.compiledURL.path) {
        states[source] = .damaged
      } else {
        states[source] = .missing
      }
    }
  }

  /// At start: what an install cut short left behind goes, a package put in the folder by hand is compiled.
  func prepare() async {
    await models.prepareOnDisk()
    await mogeModels?.prepareOnDisk()
    refreshModelState()
  }

  /// Downloads the chosen model's files (only when the user presses the button).
  func downloadModel() async {
    let source = depthSource
    guard let store = store(for: source) else { return }
    if case .downloading = modelState(of: source) { return }
    states[source] = .downloading(0)
    notice = nil
    do {
      try await store.install { [weak self] progress in
        Task { @MainActor [weak self] in
          guard let self, case .downloading = self.modelState(of: source) else { return }
          self.states[source] = .downloading(progress)
        }
      }
      states[source] = .missing
    } catch {
      states[source] = .missing
      notice = L.format(.downloadFailed, "\(error)")
    }
    refreshModelState()
    // A picture waiting for this model's depth gets it now.
    if source == depthSource, working != nil, depths[source] == nil, modelState == .ready { startDepth() }
  }

  /// Chooses which model works out the depth. A picture already on the card gets that model's depth (once; it is kept
  /// for this picture). With the model's files missing the card keeps the depth it has and says so.
  func setDepthSource(_ source: RFDepthSource) {
    let changed = source != depthSource
    depthSource = source
    if changed { onDepthSourceChange?(source) }
    refreshModelState()
    guard working != nil else { return }
    if depths[source] != nil {
      depthTask?.cancel()
      isWorking = false
      notice = nil
      activeSource = source
      depthChanged()
      return
    }
    switch modelState {
    case .ready:
      notice = nil
      startDepth()
    case .damaged: notice = L.text(.modelDamaged)
    case .downloading: break
    case .missing: notice = L.text(.modelMissing)
    }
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
    original = image
    working = small
    self.name = name
    preview = nil
    depthImage = nil
    histogram = []
    focusLevel = nil
    depths = [:]
    activeSource = nil
    focus = CGPoint(x: 0.5, y: 0.5)
    notice = nil
    startDepth()
  }

  /// Works out the chosen model's depth of the working picture, brings it to the picture's size and starts the preview.
  private func startDepth() {
    guard let small = working, let estimate = estimator(for: depthSource) else { return }
    depthTask?.cancel()
    let source = depthSource, mine = pictureNumber
    isWorking = true
    depthTask = Task { [weak self] in
      do {
        let map = try await estimate(small)
        guard let self, self.pictureNumber == mine, !Task.isCancelled else { return }
        let depth = await Task.detached(priority: .userInitiated) {
          RFImage.resample(map.logStretched(strength: source.logStrength), toWidth: small.width, height: small.height)
        }.value
        guard self.pictureNumber == mine, !Task.isCancelled else { return }
        self.depths[source] = depth
        self.isWorking = false
        if self.depthSource == source || self.activeSource == nil {
          self.activeSource = source
          self.depthChanged()
        }
      } catch {
        guard let self, self.pictureNumber == mine, !Task.isCancelled else { return }
        self.isWorking = false
        self.notice = "\(error)"
      }
    }
  }

  // MARK: The focus and the two curves

  func setFocus(x: Double, y: Double) {
    focus = CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
    updateFocusLevel()
    scheduleRender()
  }

  func setMode(_ mode: RFMode) {
    self.mode = mode
    if mode == .depthMap { updateDepthImage() } else { refreshPreview() }
  }

  func setDepthCurve(_ curve: RFCurve) {
    depthCurves[activeSource ?? depthSource] = curve
    onCurvesChange?(depthCurves, blurCurve)
    updateDepthImage()
    updateFocusLevel()
    changed()
  }

  func resetDepthCurve() { setDepthCurve(.identity) }

  func setBlurCurve(_ curve: RFCurve) {
    blurCurve = curve
    onCurvesChange?(depthCurves, blurCurve)
    changed()
  }

  func resetBlurCurve() { setBlurCurve(.defaultBlur) }

  func setLens(_ lens: RFLens) {
    guard lens != self.lens else { return }
    self.lens = lens
    onLensChange?(lens)
    changed()
  }

  func resetLens() { setLens(RFLens()) }

  /// Brings back the curves kept from last time.
  func restore(depthCurves: [RFDepthSource: RFCurve], blurCurve: RFCurve?, lens: RFLens? = nil) {
    if let lens { self.lens = lens }
    if !depthCurves.isEmpty { self.depthCurves = depthCurves }
    if let blurCurve { self.blurCurve = blurCurve }
  }

  /// A curve changed: blur now, or when the user leaves the depth map.
  private func changed() {
    if mode == .depthMap { previewIsStale = true } else { scheduleRender() }
  }

  /// Makes the blur a curve change left to be made (a tool that sets a curve wants to see it done).
  func refreshPreview() {
    if previewIsStale { scheduleRender() }
  }

  /// A new depth is in use: what is read from it, then the blur.
  private func depthChanged() {
    histogram = workingDepth.map { RFBlurPlan.histogram($0) } ?? []
    updateDepthImage()
    updateFocusLevel()
    scheduleRender()
  }

  private func updateFocusLevel() {
    guard let depth = workingDepth else { return focusLevel = nil }
    let x = Int((focus.x * Double(depth.width - 1)).rounded())
    let y = Int((focus.y * Double(depth.height - 1)).rounded())
    focusLevel = RFBlurPlan.focusLevel(depth, x: x, y: y, curve: depthCurve)
  }

  private func updateDepthImage() {
    guard let depth = workingDepth else { return depthImage = nil }
    depthImage = RFImage.grey(RFBlurPlan.greys(depth, curve: depthCurve), width: depth.width, height: depth.height)
  }

  // MARK: The blur

  /// Asks for a new preview. Renders go one after the other and a request already superseded is skipped, so dragging a
  /// curve fast costs one render, not one for every position.
  private func scheduleRender() {
    guard let working, let depth = workingDepth, let level = focusLevel else { return }
    previewIsStale = false
    generation += 1
    let mine = generation
    let curve = depthCurve, blur = blurCurve, lens = lens, render = renderBlur
    let previous = renderTask
    renderTask = Task { [weak self] in
      await previous?.value
      guard let self, self.generation == mine else { return }
      let result = await Task.detached(priority: .userInitiated) { () -> CGImage? in
        let radii = RFBlurPlan.radii(
          focusLevel: level, curve: blur,
          maxRadius: RFBlurPlan.maxRadius(forLongSide: max(working.width, working.height), lens: lens))
        return try? render(working, RFBlurPlan.levels(depth, curve: curve), radii, RFOptics(lens: lens))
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

  /// The picture at its own size with the blur of the preview, as a PNG. The depth of the small picture is expanded
  /// band by band and cut into the same levels, each band blurred with enough rows around it for the blur to reach across the join.
  func renderFullSize() async throws -> Data {
    guard let original, let depth = workingDepth, let level = focusLevel else { throw Failure.noPicture }
    let curve = depthCurve, blur = blurCurve, lens = lens, render = renderBlur, bandPixels = max(bandPixels, 1)
    return try await Task.detached(priority: .userInitiated) {
      let width = original.width, height = original.height
      let fullRadius = RFBlurPlan.maxRadius(forLongSide: max(width, height), lens: lens)
      let radii = RFBlurPlan.radii(focusLevel: level, curve: blur, maxRadius: fullRadius)
      let overlap = Int((fullRadius + 0.5).rounded(.up))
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
        let nearness = RFBlurPlan.expand(
          depth.near, width: depth.width, height: depth.height, toWidth: width, toHeight: height, rows: from..<to,
          radiusScale: 1)
        let levels = RFBlurPlan.levels(RFDepthMap(width: width, height: to - from, near: nearness), curve: curve)
        let blurred = try render(slice, levels, radii, RFOptics(lens: lens, originY: from, frameWidth: width, frameHeight: height))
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
        .resultDescription, Int((focus.x * 100).rounded()), Int((focus.y * 100).rounded()))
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
