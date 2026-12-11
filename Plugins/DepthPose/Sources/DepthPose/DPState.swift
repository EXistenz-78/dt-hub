import CoreGraphics
import DTHubPluginKit
import Foundation

/// The models the plug-in can download: Depth Anything, the whole-body pose model and MoGe (normals, and depth if chosen).
enum DPModelKind: Hashable, Sendable {
  case depth, pose, moge
}

/// The tab: the picture, the maps, the models, and what the buttons may do. The work runs off the main actor; a result
/// that comes back after the picture (or the project) changed is thrown away.
@MainActor
final class DPState: ObservableObject {
  enum ModelState: Equatable, Sendable {
    case missing, downloading(Double), ready, damaged
    /// The model of an earlier version is there and works; the current one can be downloaded.
    case outdated
  }

  /// The three checkboxes of the tab and the model chosen for the depth map.
  @Published var wantsDepth: Bool { didSet { saveChoice() } }
  @Published var wantsPose: Bool { didSet { saveChoice() } }
  @Published var wantsNormal: Bool { didSet { saveChoice() } }
  @Published var depthSource: DPDepthSource { didSet { saveChoice() } }
  @Published private(set) var image: CGImage?
  @Published private(set) var imageName = ""
  @Published private(set) var depthImage: CGImage?
  @Published private(set) var poseImage: CGImage?
  @Published private(set) var normalImage: CGImage?
  @Published private(set) var status = ""
  /// The state of each model; `modelState` (the depth model) and `poseModelState` read from it.
  @Published private(set) var modelStates: [DPModelKind: ModelState] = [.depth: .missing, .pose: .missing, .moge: .missing]
  @Published private(set) var isWorking = false
  /// Whether the plug-in is on for the job (header menu).
  @Published var active = false
  /// The folder the app lends for picture files; nil until the first `context`.
  var tempFolder: String?

  private var store: DPStore
  private let models: DPModelStore
  private let poseModels: DPModelStore?
  private let mogeModels: DPModelStore?
  private let makeMoGe: (@Sendable (URL) throws -> MoGeEstimator)?
  private let detector: any DPPoseDetecting
  private let makeDepth: @Sendable (URL) throws -> DepthEstimator
  private let makeFullPose: (@Sendable (URL) throws -> any DPFullPoseDetecting)?
  private let italian: Bool
  private var loadingChoice = false
  private var generation = 0
  /// The last MoGe run asked for: the next one waits for it, so two copies of the model are never in memory.
  private var mogeRun: Task<DPMoGeMaps, any Error>?
  private var installTasks: [DPModelKind: Task<Void, any Error>] = [:]

  /// `poseModels` and `makeFullPose` bring the whole-body pose (face and hands); without them the pose is Vision's.
  /// `mogeModels` and `makeMoGe` bring the normal map and the second depth model.
  init(
    store: DPStore, models: DPModelStore, detector: any DPPoseDetecting,
    makeDepth: @escaping @Sendable (URL) throws -> DepthEstimator, poseModels: DPModelStore? = nil,
    makeFullPose: (@Sendable (URL) throws -> any DPFullPoseDetecting)? = nil, mogeModels: DPModelStore? = nil,
    makeMoGe: (@Sendable (URL) throws -> MoGeEstimator)? = nil, italian: Bool = L.systemIsItalian
  ) {
    self.mogeModels = mogeModels
    self.makeMoGe = makeMoGe
    self.store = store
    self.models = models
    self.poseModels = poseModels
    self.detector = detector
    self.makeDepth = makeDepth
    self.makeFullPose = makeFullPose
    self.italian = italian
    let selection = store.load()
    self.wantsDepth = selection.depth
    self.wantsPose = selection.pose
    self.wantsNormal = selection.normal
    self.depthSource = selection.depthSource
  }

  /// Sets the checkboxes at once (one save). `normal` and `depthSource` left out stay as they are.
  func select(depth: Bool, pose: Bool, normal: Bool? = nil, depthSource source: DPDepthSource? = nil) {
    loadingChoice = true
    wantsDepth = depth
    wantsPose = pose
    if let normal { wantsNormal = normal }
    if let source { depthSource = source }
    loadingChoice = false
    saveChoice()
  }

  private func saveChoice() {
    guard !loadingChoice else { return }
    store.save(DPSelection(depth: wantsDepth, pose: wantsPose, normal: wantsNormal, depthSource: depthSource))
  }

  /// A word of the tab in the language of the state.
  func text(_ key: L.Key) -> String { L.text(key, italian: italian) }

  // MARK: What the buttons may do

  /// «Downloading… 42%» in the language of the state.
  func downloadingText(_ fraction: Double) -> String {
    L.format(.downloading, Int((fraction * 100).rounded()), italian: italian)
  }

  /// The state of the depth model.
  var modelState: ModelState { modelStates[.depth] ?? .missing }
  /// The state of the whole-body pose model.
  var poseModelState: ModelState { modelStates[.pose] ?? .missing }
  /// The state of the MoGe model.
  var normalModelState: ModelState { modelStates[.moge] ?? .missing }
  var normalAvailable: Bool { mogeModels != nil && normalModelState == .ready }
  /// Whether the tab has a second depth model to offer.
  var offersMoGe: Bool { mogeModels != nil }
  /// The model chosen for the depth map is there (the other one never stands in for it).
  var depthAvailable: Bool { depthSource == .moge ? normalAvailable : depthAnythingUsable }
  /// Depth Anything can make a map: with the current model, or with the one of before (also while updating).
  var depthAnythingUsable: Bool {
    modelState == .ready || modelState == .outdated || (isDownloading(.depth) && models.hasPreviousOnDisk)
  }
  var showsDownloadButton: Bool {
    depthSource == .depthAnything && (modelState == .missing || modelState == .damaged || modelState == .outdated)
  }
  /// MoGe is not there and something asks for it.
  var showsNormalDownloadButton: Bool {
    offersMoGe && (wantsNormal || depthSource == .moge) && (normalModelState == .missing || normalModelState == .damaged)
  }
  /// The pose model can be downloaded (the plug-in has a place for it) and is not there.
  var showsPoseDownloadButton: Bool {
    poseModels != nil && (poseModelState == .missing || poseModelState == .damaged)
  }
  /// The line under the Create button: what happened last, or, when nothing ticked can be made, what to download.
  var notice: String {
    guard status.isEmpty, image != nil, !isWorking, !canCreate else { return status }
    if wantsDepth && depthSource == .depthAnything { return text(.depthMissing) }
    return wantsNormal || wantsDepth ? text(.normalMissing) : ""
  }
  var canCreate: Bool {
    image != nil && !isWorking && ((wantsDepth && depthAvailable) || wantsPose || (wantsNormal && normalAvailable))
  }
  /// A copy on the Desktop needs a map, not the plug-in being on for the job.
  var canSave: Bool { !isWorking && hasChosenMap }
  var canSend: Bool { active && !isWorking && hasChosenMap }

  /// The maps the checkboxes ask for, among the ones made.
  private var chosenMaps: (depth: CGImage?, pose: CGImage?, normal: CGImage?) {
    (wantsDepth ? depthImage : nil, wantsPose ? poseImage : nil, wantsNormal ? normalImage : nil)
  }

  private var hasChosenMap: Bool {
    chosenMaps.depth != nil || chosenMaps.pose != nil || chosenMaps.normal != nil
  }

  // MARK: The picture

  func setImage(data: Data, name: String) {
    guard let loaded = DPImage.load(data: data) else {
      status = text(.unreadableImage)
      return
    }
    replaceImage(loaded, name: name)
  }

  func setImage(file: URL) {
    guard let loaded = DPImage.load(file: file) else {
      status = text(.unreadableImage)
      return
    }
    replaceImage(loaded, name: file.lastPathComponent)
  }

  /// A picture that is already open (the tools of an agent load the file themselves to be able to refuse it first).
  func setImage(_ loaded: CGImage, name: String) { replaceImage(loaded, name: name) }

  /// Something was dropped that is not a picture (an address, text).
  func dropHadNoPicture() { status = text(.unreadableImage) }

  private func replaceImage(_ loaded: CGImage, name: String) {
    generation += 1
    mogeRun?.cancel()
    isWorking = false
    image = loaded
    imageName = name
    depthImage = nil
    poseImage = nil
    normalImage = nil
    status = ""
  }

  // MARK: Creating the maps

  func create() async {
    guard let image, !isWorking else { return }
    let token = generation
    var wantDepth = wantsDepth
    let wantPose = wantsPose
    var wantNormal = wantsNormal
    let source = depthSource
    guard wantDepth || wantPose || wantNormal else { return }
    var notes: [String] = []
    let dropsDepth = wantDepth && !depthAvailable
    let dropsMoGe = (wantNormal && !normalAvailable) || (dropsDepth && source == .moge)
    if dropsDepth { wantDepth = false }
    if wantNormal && !normalAvailable { wantNormal = false }
    guard wantDepth || wantPose || wantNormal else {
      status = text(dropsDepth && source == .depthAnything ? .depthMissing : .normalMissing)
      return
    }
    if dropsDepth && source == .depthAnything {
      notes.append(text(wantPose && !wantNormal && !dropsMoGe ? .poseOnlyBecauseNoModel : .depthSkipped))
    }
    if dropsMoGe { notes.append(text(.normalModelMissing)) }
    isWorking = true
    status = text(.creating)

    let (models, makeDepth, detector) = (models, makeDepth, detector)
    let fullPose: (store: DPModelStore, make: @Sendable (URL) throws -> any DPFullPoseDetecting)? =
      (poseModelState == .ready) ? poseModels.flatMap { store in makeFullPose.map { (store, $0) } } : nil
    var depth: CGImage?
    var pose: CGImage?
    var damaged = false
    var poseDamaged = false
    var normal: CGImage?
    var mogeDamaged = false
    var mogeFailed = false
    if wantDepth && source == .depthAnything {
      do {
        depth = try await Task.detached(priority: .userInitiated) {
          try makeDepth(models.usableURL).depthMap(for: image)
        }.value
      } catch {
        damaged = true
      }
    }
    // One run of MoGe gives whatever is asked of it.
    let mogeDepth = wantDepth && source == .moge
    if (wantNormal || mogeDepth), let store = mogeModels, let makeMoGe {
      do {
        guard token == generation else { return }
        let wantsNormals = wantNormal
        let previous = mogeRun
        let run = Task.detached(priority: .userInitiated) {
          _ = await previous?.result
          try Task.checkCancellation()
          let made = try makeMoGe(store.compiledURL).maps(for: image, normal: wantsNormals, depth: mogeDepth)
          return DPMoGeMaps(normal: made.normal, depth: made.depth)
        }
        mogeRun = run
        let maps = try await run.value
        normal = maps.normal
        if mogeDepth { depth = maps.depth }
      } catch DPMoGeError.cannotLoad {
        mogeDamaged = true
      } catch {
        mogeFailed = true
      }
    }
    if wantPose {
      do {
        var figures: [DPFigure]?
        if let fullPose {
          do {
            figures = try await Task.detached(priority: .userInitiated) {
              try await fullPose.make(fullPose.store.compiledURL).figures(in: image)
            }.value
          } catch {
            poseDamaged = true  // the model does not open or fails: Vision takes over
          }
        }
        if figures == nil {
          figures = try await detector.people(in: image).map { DPFigure(body: $0) }
        }
        pose = DPPoseRenderer.render(figures ?? [], width: image.width, height: image.height)
        if pose == nil { notes.append(text(.noPerson)) }
      } catch {
        notes.append(text(.unreadableImage))
      }
    }
    guard token == generation else { return }
    isWorking = false
    depthImage = depth
    poseImage = pose
    normalImage = normal
    if mogeDamaged {
      modelStates[.moge] = .damaged
      notes.append(text(.normalModelDamaged))
    }
    if mogeFailed { notes.append(text(.normalFailed)) }
    if damaged {
      if !isDownloading(.depth) { modelStates[.depth] = .damaged }
      notes.append(text(.modelDamaged))
    }
    if poseDamaged {
      modelStates[.pose] = .damaged
      notes.append(text(.poseModelDamaged))
    }
    status = notes.isEmpty ? text(.created) : notes.joined(separator: " ")
  }

  // MARK: Sending

  /// Writes the chosen maps in the picture folder and contributes them to the Moodboard.
  /// Returns whether the app took the maps (a conflict with the Moodboard still counts: they went in).
  @discardableResult
  func send(contribute: @MainActor ([String: Any]) async -> [String: Any]?) async -> Bool {
    let (depth, pose, normal) = chosenMaps
    guard hasChosenMap else {
      status = text(.noMapsToSend)
      return false
    }
    guard let tempFolder else {
      status = text(.noFolder)
      return false
    }
    var depthPath: String?
    var posePath: String?
    var normalPath: String?
    do {
      try FileManager.default.createDirectory(atPath: tempFolder, withIntermediateDirectories: true)
      if let depth, let png = DPPoseRenderer.pngData(depth) {
        depthPath = (tempFolder as NSString).appendingPathComponent(DPMessages.depthFile)
        try png.write(to: URL(fileURLWithPath: depthPath!))
      }
      if let pose, let png = DPPoseRenderer.pngData(pose) {
        posePath = (tempFolder as NSString).appendingPathComponent(DPMessages.poseFile)
        try png.write(to: URL(fileURLWithPath: posePath!))
      }
      if let normal, let png = DPPoseRenderer.pngData(normal) {
        normalPath = (tempFolder as NSString).appendingPathComponent(DPMessages.normalFile)
        try png.write(to: URL(fileURLWithPath: normalPath!))
      }
    } catch {
      status = text(.writeFailed)
      return false
    }
    let answer = await contribute(["moodboard": DPMessages.moodboard(depthPath: depthPath, posePath: posePath, normalPath: normalPath)])
    status = describe(answer)
    guard let answer, answer["type"] as? String != "error" else { return false }
    return (answer["problems"] as? [String] ?? []).isEmpty
  }

  /// Saves the chosen maps on the Desktop as "Depth NNN.png", "Pose NNN.png" and "Normal NNN.png".
  func saveToDesktop(in folder: URL = DPDesktopSaver.desktopFolder) {
    let (depth, pose, normal) = chosenMaps
    guard hasChosenMap else {
      status = text(.noMapsToSend)
      return
    }
    var saved: [String] = []
    do {
      if let depth, let png = DPPoseRenderer.pngData(depth) {
        saved.append(try DPDesktopSaver.save(png, prefix: "Depth ", in: folder).lastPathComponent)
      }
      if let pose, let png = DPPoseRenderer.pngData(pose) {
        saved.append(try DPDesktopSaver.save(png, prefix: "Pose ", in: folder).lastPathComponent)
      }
      if let normal, let png = DPPoseRenderer.pngData(normal) {
        saved.append(try DPDesktopSaver.save(png, prefix: "Normal ", in: folder).lastPathComponent)
      }
    } catch {
      status = text(.saveFailed)
      return
    }
    status = L.format(.savedDesktop, saved.joined(separator: ", "), italian: italian)
  }

  private func describe(_ answer: [String: Any]?) -> String {
    guard let answer else { return text(.notAnswered) }
    if answer["type"] as? String == "error" { return answer["text"] as? String ?? text(.notAnswered) }
    if let problems = answer["problems"] as? [String], !problems.isEmpty {
      return L.format(.sentWithProblems, problems.joined(separator: "; "), italian: italian)
    }
    let conflicts = answer["conflicts"] as? Int ?? 0
    return conflicts > 0 ? L.format(.sentWithConflicts, conflicts, italian: italian) : text(.sent)
  }

  // MARK: The models

  private func store(for kind: DPModelKind) -> DPModelStore? {
    switch kind {
    case .depth: models
    case .pose: poseModels
    case .moge: mogeModels
    }
  }

  /// MoGe first: its check only looks at files, while the others open their model.
  private var kinds: [DPModelKind] { [.moge, .depth, .pose].filter { store(for: $0) != nil } }

  private func isDownloading(_ kind: DPModelKind) -> Bool {
    if case .downloading = modelStates[kind] ?? .missing { return true }
    return false
  }

  /// At launch: forgets what an install cut short left behind; a package someone put in a model folder by hand
  /// (no compiled model yet) is checked and compiled; then looks at the disk.
  func prepare() async {
    for kind in kinds {
      guard let store = store(for: kind) else { continue }
      await Task.detached { await store.prepareOnDisk() }.value
    }
    await refreshModelState()
  }

  /// Looks at the disk again (off the main actor: opening a model takes a moment).
  func refreshModelState() async {
    for kind in kinds {
      guard !isDownloading(kind), let store = store(for: kind) else { continue }
      let found = await Task.detached { () -> ModelState in
        if store.isPresent() { return .ready }
        if FileManager.default.fileExists(atPath: store.compiledURL.path) { return .damaged }
        return store.previousIsPresent() ? .outdated : .missing
      }.value
      if !isDownloading(kind) { modelStates[kind] = found }
    }
  }

  /// Another plug-in may have put a missing model in the shared folder since the last look.
  func noticeNewModels() async {
    for kind in kinds {
      let known = modelStates[kind] ?? .missing
      guard known == .missing || known == .outdated, let store = store(for: kind) else { continue }
      if await Task.detached(operation: { store.isPresent() }).value, !isDownloading(kind) { modelStates[kind] = .ready }
    }
  }

  func downloadModel(_ kind: DPModelKind = .depth) async {
    guard let store = store(for: kind), !isDownloading(kind) else { return }
    let damaged = modelStates[kind] == .damaged
    modelStates[kind] = .downloading(0)
    status = ""
    let owner = WeakState(self)
    let task = Task<Void, any Error>.detached {
      if !damaged, store.isPresent() { return }  // already there: another plug-in got it
      try await store.install { progress in
        Task { @MainActor in owner.value?.downloadProgress(kind, progress) }
      }
    }
    installTasks[kind] = task
    do {
      try await task.value
      installTasks[kind] = nil
      modelStates[kind] = .missing
      await refreshModelState()
    } catch {
      installTasks[kind] = nil
      modelStates[kind] = .missing
      if (error as? DPModelError) != .cancelled {
        status = L.format(.downloadFailed, Self.reason(for: error), italian: italian)
      }
      await refreshModelState()
    }
  }

  func cancelDownload(_ kind: DPModelKind = .depth) { installTasks[kind]?.cancel() }

  private func downloadProgress(_ kind: DPModelKind, _ value: Double) {
    guard installTasks[kind] != nil, isDownloading(kind) else { return }
    modelStates[kind] = .downloading(value)
  }

  private static func reason(for error: any Error) -> String {
    switch error as? DPModelError {
    case .network(let message): message
    case .wrongSize, .wrongChecksum: "the file is incomplete or damaged"
    case .notAllowed: "address not allowed"
    case .compileFailed: "the model could not be prepared"
    case .busy: "a download is already running"
    case .cancelled: "cancelled"
    case nil: error.localizedDescription
    }
  }

  // MARK: The app talks

  /// The first `project` message and the ones after: the mode is the project's; the picture and the maps are not kept.
  func switchProject(folder: URL, adoptLegacy: Bool) {
    store.folder = folder
    if adoptLegacy { store.adoptLegacy() }
    let selection = store.load()
    loadingChoice = true
    wantsDepth = selection.depth
    wantsPose = selection.pose
    wantsNormal = selection.normal
    depthSource = selection.depthSource
    loadingChoice = false
    generation += 1
    mogeRun?.cancel()
    isWorking = false
    image = nil
    imageName = ""
    depthImage = nil
    poseImage = nil
    normalImage = nil
    status = ""
  }

  func apply(context data: Data) {
    if let context = try? JSONDecoder().decode(DTHubContext.self, from: data) { tempFolder = context.tempFolder }
  }
}

/// What one run of MoGe made, carried back to the main actor.
private struct DPMoGeMaps: @unchecked Sendable {
  let normal: CGImage?
  let depth: CGImage?
}

/// A reference to the state a progress callback of another thread may hold without keeping it alive.
private final class WeakState: @unchecked Sendable {
  weak var value: DPState?
  init(_ value: DPState) { self.value = value }
}
