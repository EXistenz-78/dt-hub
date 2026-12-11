import CoreGraphics
import Foundation
import Testing

@testable import DepthPose

/// Answers with the people it is given; can wait at a gate to let the test change things meanwhile.
final class FakeDetector: DPPoseDetecting, @unchecked Sendable {
  var people: [DPPerson]
  var gate: AsyncGate?
  private let lock = NSLock()
  private var _calls = 0
  var calls: Int { lock.withLock { _calls } }
  init(people: [DPPerson] = []) { self.people = people }

  func people(in image: CGImage) async throws -> [DPPerson] {
    lock.withLock { _calls += 1 }
    if let gate { await gate.wait() }
    return people
  }
}

let standingPerson: DPPerson = [
  .nose: DPPoint(x: 0.5, y: 0.2, confidence: 1), .neck: DPPoint(x: 0.5, y: 0.5, confidence: 1),
  .rightShoulder: DPPoint(x: 0.25, y: 0.5, confidence: 1),
]

@MainActor
@Suite("DPState")
struct DPStateTests {
  struct Rig {
    let state: DPState
    let detector: FakeDetector
    let downloader: FakeDownloader
    let models: DPModelStore
    let temp: URL
    let spy: ContributionSpy
    var geometry = FakeGeometryModel()
    var mogeDownloader = FakeDownloader()
    var depthURLs = LockedValue<[String]>([])
  }

  @MainActor final class ContributionSpy {
    var contributions: [[String: Any]] = []
    var answer: [String: Any]? = ["type": "ok", "conflicts": 0]
  }

  private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("dpst-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// A state with fakes for Vision, the model and the network. `modelReady` installs the fake model first.
  private func rig(
    modelReady: Bool, people: [DPPerson] = [standingPerson], opens: Bool = true, normalReady: Bool = false
  ) async throws -> Rig {
    let root = try folder()
    let downloader = FakeDownloader()
    downloader.contents = ["Manifest.json": Data("{}".utf8)]
    let opensNow = LockedValue(true)
    var models = DPModelStore(
      folder: root.appendingPathComponent("model"),
      files: [DPModelFile(path: "M.mlpackage/Manifest.json", size: 2, sha256: nil)], packageName: "M.mlpackage",
      downloader: downloader,
      compile: { package in
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("c-\(UUID().uuidString).mlmodelc")
        try FileManager.default.copyItem(at: package, to: out)
        try Data("ok".utf8).write(to: out.appendingPathComponent("marker"))
        return out
      },
      validate: { opensNow.value && FileManager.default.fileExists(atPath: $0.appendingPathComponent("marker").path) })
    models.previousPackageName = "Old.mlpackage"
    let depthURLs = LockedValue<[String]>([])
    if modelReady { try await models.install { _ in } }
    opensNow.set(opens)  // a model that was fine when installed and does not open any more
    let detector = FakeDetector(people: people)
    let geometry = FakeGeometryModel()
    geometry.makePoints = { TiltedPlane.points(width: $0, height: $1) }
    let mogeDownloader = FakeDownloader()
    mogeDownloader.contents = ["Manifest.json": Data("{}".utf8)]
    let moge = DPModelStore(
      folder: root.appendingPathComponent("moge"),
      files: [DPModelFile(path: "G.mlpackage/Manifest.json", size: 2, sha256: nil)], packageName: "G.mlpackage",
      downloader: mogeDownloader,
      compile: { package in
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("c-\(UUID().uuidString).mlmodelc")
        try FileManager.default.copyItem(at: package, to: out)
        return out
      }, validate: { _ in true })
    if normalReady { try await moge.install { _ in } }
    let defaults = UserDefaults(suiteName: "dp-state-\(UUID().uuidString)")!
    let state = DPState(
      store: DPStore(defaults: defaults), models: models, detector: detector,
      makeDepth: { url in
        depthURLs.update { $0.append(url.lastPathComponent) }
        return DepthEstimator(model: FakeDepthModel())
      }, mogeModels: moge,
      makeMoGe: { _ in MoGeEstimator(model: geometry) }, italian: false)
    state.tempFolder = root.appendingPathComponent("temp").path
    state.active = true
    await state.refreshModelState()
    return Rig(
      state: state, detector: detector, downloader: downloader, models: models, temp: root, spy: ContributionSpy(),
      geometry: geometry, mogeDownloader: mogeDownloader, depthURLs: depthURLs)
  }

  private func picture() -> Data { Pictures.data(Pictures.image(width: 80, height: 60)) }

  @Test func createWithBothMakesBothMaps() async throws {
    let r = try await rig(modelReady: true)
    r.state.select(depth: true, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    #expect(r.state.depthImage?.width == 80 && r.state.poseImage?.width == 80)
    #expect(r.state.status == L.text(.created, italian: false))
    #expect(!r.state.isWorking)
  }

  @Test func createWithDepthOnlyDoesNotRunVision() async throws {
    let r = try await rig(modelReady: true)
    r.state.select(depth: true, pose: false)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    #expect(r.state.depthImage != nil && r.state.poseImage == nil)
    #expect(r.detector.calls == 0)
  }

  @Test func createWithPoseOnlyWorksWithoutTheModel() async throws {
    let r = try await rig(modelReady: false)
    r.state.select(depth: false, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    #expect(r.state.poseImage != nil && r.state.depthImage == nil)
  }

  @Test func bothWithoutTheModelMakesOnlyThePoseAndSaysSo() async throws {
    let r = try await rig(modelReady: false)
    r.state.select(depth: true, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    #expect(r.state.poseImage != nil && r.state.depthImage == nil)
    #expect(r.state.status == L.text(.poseOnlyBecauseNoModel, italian: false))
  }

  @Test func depthOnlyWithoutTheModelAsksToDownload() async throws {
    let r = try await rig(modelReady: false)
    r.state.select(depth: true, pose: false)
    r.state.setImage(data: picture(), name: "a.png")
    #expect(!r.state.canCreate)
    await r.state.create()
    #expect(r.state.depthImage == nil)
    #expect(r.state.status == L.text(.depthMissing, italian: false))
  }

  @Test func noPersonSaysSoAndKeepsTheDepth() async throws {
    let r = try await rig(modelReady: true, people: [])
    r.state.select(depth: true, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    #expect(r.state.depthImage != nil && r.state.poseImage == nil)
    #expect(r.state.status == L.text(.noPerson, italian: false))
  }

  @Test func anUnreadableImageSaysSoAndKeepsTheOldOne() async throws {
    let r = try await rig(modelReady: true)
    r.state.setImage(data: picture(), name: "a.png")
    r.state.setImage(data: Data("garbage".utf8), name: "b.png")
    #expect(r.state.status == L.text(.unreadableImage, italian: false))
    #expect(r.state.imageName == "a.png" && r.state.image != nil)
  }

  @Test func replacingTheImageClearsTheMaps() async throws {
    let r = try await rig(modelReady: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    #expect(r.state.depthImage != nil)
    r.state.setImage(data: picture(), name: "b.png")
    #expect(r.state.depthImage == nil && r.state.poseImage == nil && r.state.imageName == "b.png")
  }

  @Test func aResultThatArrivesAfterANewImageIsDiscarded() async throws {
    let r = try await rig(modelReady: true)
    let gate = AsyncGate()
    r.detector.gate = gate
    r.state.select(depth: false, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    let work = Task { await r.state.create() }
    while r.detector.calls == 0 { try await Task.sleep(for: .milliseconds(5)) }
    r.state.setImage(data: picture(), name: "b.png")
    await gate.release()
    await work.value
    #expect(r.state.poseImage == nil && r.state.depthImage == nil)
    #expect(!r.state.isWorking)
  }

  @Test func sendWritesThePNGsAndContributesOnlyTheChosenMaps() async throws {
    let r = try await rig(modelReady: true)
    r.state.select(depth: true, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    r.state.select(depth: false, pose: true)  // the maps exist, only the pose is wanted
    await r.state.send { [spy = r.spy] in spy.contributions.append($0); return spy.answer }
    let sent = try #require(r.spy.contributions.first?["moodboard"] as? [[String: Any]])
    #expect(sent.map { $0["name"] as? String } == ["Pose"])
    let path = try #require(sent.first?["path"] as? String)
    #expect(path == r.state.tempFolder! + "/" + DPMessages.poseFile)
    #expect(FileManager.default.fileExists(atPath: path))
    #expect(r.state.status == L.text(.sent, italian: false))
  }

  @Test func sendWithBothSendsDepthThenPose() async throws {
    let r = try await rig(modelReady: true)
    r.state.select(depth: true, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    await r.state.send { [spy = r.spy] in spy.contributions.append($0); return spy.answer }
    let sent = try #require(r.spy.contributions.first?["moodboard"] as? [[String: Any]])
    #expect(sent.map { $0["name"] as? String } == ["Depth", "Pose"])
  }

  @Test func sendWithoutATempFolderSaysSoAndSendsNothing() async throws {
    let r = try await rig(modelReady: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    r.state.tempFolder = nil
    await r.state.send { [spy = r.spy] in spy.contributions.append($0); return spy.answer }
    #expect(r.spy.contributions.isEmpty)
    #expect(r.state.status == L.text(.noFolder, italian: false))
  }

  @Test func sendReportsConflictsProblemsErrorsAndSilence() async throws {
    let r = try await rig(modelReady: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    func send(_ answer: [String: Any]?) async -> String {
      await r.state.send { _ in answer }
      return r.state.status
    }
    #expect(await send(["type": "ok", "conflicts": 2]) == L.format(.sentWithConflicts, 2, italian: false))
    #expect(await send(["type": "ok", "problems": ["p"]]).contains("p"))
    #expect(await send(["type": "error", "text": "x"]) == "x")
    #expect(await send(nil) == L.text(.notAnswered, italian: false))
  }

  private func desktop() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("dpst-desk-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func names(_ folder: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
  }

  @Test func saveToDesktopWritesTheChosenMapsWithTheFirstFreeNumbers() async throws {
    let r = try await rig(modelReady: true)
    let desk = try desktop()
    defer { try? FileManager.default.removeItem(at: desk) }
    r.state.select(depth: true, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    r.state.saveToDesktop(in: desk)
    #expect(names(desk) == ["Depth 001.png", "Pose 001.png"])
    #expect(r.state.status == L.format(.savedDesktop, "Depth 001.png, Pose 001.png", italian: false))
    r.state.saveToDesktop(in: desk)
    #expect(names(desk) == ["Depth 001.png", "Depth 002.png", "Pose 001.png", "Pose 002.png"])
  }

  @Test func onlyTheChosenMapsAreSavedToTheDesktop() async throws {
    let r = try await rig(modelReady: true)
    let desk = try desktop()
    defer { try? FileManager.default.removeItem(at: desk) }
    r.state.select(depth: true, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    r.state.select(depth: false, pose: true)
    r.state.saveToDesktop(in: desk)
    #expect(names(desk) == ["Pose 001.png"])
  }

  @Test func savingBeforeThereIsAMapSaysSoAndWritesNothing() async throws {
    let r = try await rig(modelReady: true)
    let desk = try desktop()
    defer { try? FileManager.default.removeItem(at: desk) }
    #expect(!r.state.canSave)
    r.state.saveToDesktop(in: desk)
    #expect(names(desk).isEmpty)
    #expect(r.state.status == L.text(.noMapsToSend, italian: false))
  }

  @Test func savingToAFolderThatIsNotThereSaysSo() async throws {
    let r = try await rig(modelReady: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    r.state.saveToDesktop(in: r.temp.appendingPathComponent("nowhere"))
    #expect(r.state.status == L.text(.saveFailed, italian: false))
  }

  @Test func theDesktopCopyDoesNotNeedThePluginOnTheJob() async throws {
    let r = try await rig(modelReady: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    #expect(r.state.canSave && r.state.canSend)
    r.state.active = false
    #expect(r.state.canSave && !r.state.canSend)
  }

  @Test func sendIsDisabledUntilThereIsSomethingToSendAndThePluginIsOn() async throws {
    let r = try await rig(modelReady: true)
    #expect(!r.state.canSend)
    r.state.setImage(data: picture(), name: "a.png")
    #expect(!r.state.canSend)
    await r.state.create()
    #expect(r.state.canSend)
    r.state.active = false
    #expect(!r.state.canSend)
    r.state.active = true
    r.state.select(depth: true, pose: false)
    r.state.setImage(data: picture(), name: "b.png")
    #expect(!r.state.canSend)
  }

  @Test func theDownloadFollowsTheStoreFromMissingToReady() async throws {
    let r = try await rig(modelReady: false)
    #expect(r.state.modelState == .missing && r.state.showsDownloadButton && !r.state.depthAvailable)
    let gate = AsyncGate()
    r.downloader.gate = gate
    let work = Task { await r.state.downloadModel() }
    while r.downloader.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    if case .downloading = r.state.modelState {} else { Issue.record("not downloading: \(r.state.modelState)") }
    await gate.release()
    await work.value
    #expect(r.state.modelState == .ready && !r.state.showsDownloadButton && r.state.depthAvailable)
  }

  @Test func aFailedDownloadGoesBackToMissingWithTheReason() async throws {
    let r = try await rig(modelReady: false)
    r.downloader.failOn = "Manifest.json"
    await r.state.downloadModel()
    #expect(r.state.modelState == .missing)
    #expect(r.state.status.contains("boom"))
  }

  @Test func cancellingTheDownloadGoesBackToMissing() async throws {
    let r = try await rig(modelReady: false)
    let gate = AsyncGate()
    r.downloader.gate = gate
    let work = Task { await r.state.downloadModel() }
    while r.downloader.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    r.state.cancelDownload()
    await gate.release()
    await work.value
    #expect(r.state.modelState == .missing)
  }

  @Test func aModelThatDoesNotOpenIsDamaged() async throws {
    let r = try await rig(modelReady: true, opens: false)
    #expect(r.state.modelState == .damaged && r.state.showsDownloadButton && !r.state.depthAvailable)
  }

  @Test func changingProjectKeepsOnlyTheMode() async throws {
    let r = try await rig(modelReady: true)
    let project = r.temp.appendingPathComponent("project")
    r.state.switchProject(folder: project, adoptLegacy: false)
    r.state.select(depth: false, pose: true)
    r.state.setImage(data: picture(), name: "a.png")
    await r.state.create()
    r.state.switchProject(folder: project, adoptLegacy: false)
    #expect(!r.state.wantsDepth && r.state.wantsPose)
    #expect(r.state.image == nil && r.state.poseImage == nil && r.state.imageName.isEmpty)
  }

  @Test func theFirstProjectAdoptsTheModeOfBeforeProjects() async throws {
    let r = try await rig(modelReady: true)
    r.state.select(depth: true, pose: false)  // saved in the defaults: there is no project yet
    r.state.switchProject(folder: r.temp.appendingPathComponent("first"), adoptLegacy: true)
    #expect(r.state.wantsDepth && !r.state.wantsPose)
  }

  @Test func aPackageFoundInTheModelFolderIsCompiledAtLaunch() async throws {
    let r = try await rig(modelReady: false)
    #expect(r.state.modelState == .missing)
    // Someone put the package where the plug-in keeps it (no download): `prepare` takes it.
    let package = r.models.packageURL
    try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
    try Data("{}".utf8).write(to: package.appendingPathComponent("Manifest.json"))
    await r.state.prepare()
    #expect(r.state.modelState == .ready)
  }

  @Test func prepareLeavesAnIncompletePackageAlone() async throws {
    let r = try await rig(modelReady: false)
    try FileManager.default.createDirectory(at: r.models.packageURL, withIntermediateDirectories: true)
    await r.state.prepare()  // the package has none of its files
    #expect(r.state.modelState == .missing)
  }

  @Test func theContextSetsTheTempFolder() async throws {
    let r = try await rig(modelReady: true)
    r.state.apply(context: Data(#"{"type":"context","tempFolder":"/tmp/xyz"}"#.utf8))
    #expect(r.state.tempFolder == "/tmp/xyz")
  }

  @Test func withNoMapChosenThereIsNothingToCreate() async throws {
    let r = try await rig(modelReady: true)
    r.state.setImage(data: picture(), name: "a.png")
    #expect(r.state.canCreate)
    r.state.select(depth: false, pose: false)
    #expect(!r.state.canCreate)
    r.state.select(depth: false, pose: true)
    #expect(r.state.canCreate)
  }

  @Test func theTwoChoicesAreIndependent() async throws {
    let r = try await rig(modelReady: true)
    r.state.wantsDepth = false
    #expect(!r.state.wantsDepth && r.state.wantsPose)
    r.state.wantsPose = false
    r.state.wantsDepth = true
    #expect(r.state.wantsDepth && !r.state.wantsPose)
  }

  @Test func createIsDisabledWithoutAnImage() async throws {
    let r = try await rig(modelReady: true)
    #expect(!r.state.canCreate)
    r.state.setImage(data: picture(), name: "a.png")
    #expect(r.state.canCreate)
  }

  // MARK: Normals and the depth model choice

  private func ready(_ r: Rig, depth: Bool, pose: Bool, normal: Bool, source: DPDepthSource = .depthAnything) {
    r.state.select(depth: depth, pose: pose, normal: normal, depthSource: source)
    r.state.setImage(data: picture(), name: "a.png")
  }

  @Test func normalAloneMakesOnlyTheNormalMap() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    ready(r, depth: false, pose: false, normal: true)
    #expect(r.state.canCreate)
    await r.state.create()
    #expect(r.state.normalImage?.width == 80 && r.state.normalImage?.height == 60)
    #expect(r.state.depthImage == nil && r.state.poseImage == nil && r.detector.calls == 0)
    #expect(r.state.canSave && r.state.canSend)
    #expect(r.state.status == L.text(.created, italian: false))
  }

  @Test func normalAloneWithoutItsModelAsksToDownload() async throws {
    let r = try await rig(modelReady: true)
    ready(r, depth: false, pose: false, normal: true)
    #expect(!r.state.canCreate && r.state.showsNormalDownloadButton)
    await r.state.create()
    #expect(r.state.normalImage == nil)
    #expect(r.state.status == L.text(.normalMissing, italian: false))
  }

  @Test func normalMissingBesidePoseSaysSo() async throws {
    let r = try await rig(modelReady: true)
    ready(r, depth: false, pose: true, normal: true)
    await r.state.create()
    #expect(r.state.poseImage != nil && r.state.normalImage == nil)
    #expect(r.state.status == L.text(.normalModelMissing, italian: false))
  }

  @Test func depthAnythingMissingBesideNormalsSkipsOnlyTheDepth() async throws {
    let r = try await rig(modelReady: false, normalReady: true)
    ready(r, depth: true, pose: false, normal: true)
    await r.state.create()
    #expect(r.state.depthImage == nil && r.state.normalImage != nil)
    #expect(r.state.status == L.text(.depthSkipped, italian: false))
  }

  @Test func mogeDepthUsesTheMoGeModelOnly() async throws {
    let r = try await rig(modelReady: false, normalReady: true)
    ready(r, depth: true, pose: false, normal: false, source: .moge)
    #expect(r.state.depthAvailable && r.state.canCreate && !r.state.showsDownloadButton)
    await r.state.create()
    #expect(r.state.depthImage?.width == 80 && r.state.normalImage == nil)
    #expect(r.geometry.received.count == 1)
  }

  @Test func mogeChosenButMissingDoesNotFallBack() async throws {
    let r = try await rig(modelReady: true)
    ready(r, depth: true, pose: true, normal: false, source: .moge)
    #expect(!r.state.depthAvailable && r.state.showsNormalDownloadButton)
    await r.state.create()
    #expect(r.state.depthImage == nil && r.state.poseImage != nil)
    #expect(r.state.status == L.text(.normalModelMissing, italian: false))
  }

  @Test func depthAndNormalsFromMoGeRunItOnce() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    ready(r, depth: true, pose: false, normal: true, source: .moge)
    await r.state.create()
    #expect(r.state.depthImage != nil && r.state.normalImage != nil)
    #expect(r.geometry.received.count == 1)
  }

  @Test func aMoGeThatFailsIsDamaged() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    r.geometry.failure = DPMoGeError.cannotLoad
    ready(r, depth: false, pose: true, normal: true)
    await r.state.create()
    #expect(r.state.normalImage == nil && r.state.poseImage != nil)
    #expect(r.state.normalModelState == .damaged && r.state.showsNormalDownloadButton)
    #expect(r.state.status == L.text(.normalModelDamaged, italian: false))
  }

  @Test func aNewPictureThrowsAwayTheLateNormalMap() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    let gate = DispatchSemaphore(value: 0)
    r.geometry.gate = gate
    ready(r, depth: false, pose: false, normal: true)
    let work = Task { await r.state.create() }
    while r.geometry.received.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    r.state.setImage(data: picture(), name: "b.png")
    gate.signal()
    await work.value
    #expect(r.state.normalImage == nil && !r.state.isWorking)
  }

  @Test func theMoGeDownloadShowsOnlyWhenSomethingWantsIt() async throws {
    let r = try await rig(modelReady: true)
    #expect(!r.state.showsNormalDownloadButton)
    r.state.wantsNormal = true
    #expect(r.state.showsNormalDownloadButton)
    await r.state.downloadModel(.moge)
    #expect(r.state.normalModelState == .ready && r.state.normalAvailable && !r.state.showsNormalDownloadButton)
  }

  @Test func sendingPutsDepthPoseNormalInThatOrder() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    ready(r, depth: true, pose: true, normal: true)
    await r.state.create()
    await r.state.send { [spy = r.spy] in spy.contributions.append($0); return spy.answer }
    let sent = try #require(r.spy.contributions.first?["moodboard"] as? [[String: Any]])
    #expect(sent.map { $0["name"] as? String } == ["Depth", "Pose", "Normal"])
    let path = try #require(sent.last?["path"] as? String)
    #expect(path == r.state.tempFolder! + "/" + DPMessages.normalFile)
    #expect(FileManager.default.fileExists(atPath: path))
  }

  @Test func savingWritesNormal001() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    let desk = try desktop()
    defer { try? FileManager.default.removeItem(at: desk) }
    ready(r, depth: false, pose: false, normal: true)
    await r.state.create()
    r.state.saveToDesktop(in: desk)
    #expect(names(desk) == ["Normal 001.png"])
  }

  @Test func theProjectKeepsTheNormalAndTheDepthSource() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    let project = r.temp.appendingPathComponent("p")
    r.state.switchProject(folder: project, adoptLegacy: false)
    r.state.wantsNormal = true
    r.state.depthSource = .moge
    r.state.switchProject(folder: r.temp.appendingPathComponent("other"), adoptLegacy: false)
    #expect(!r.state.wantsNormal && r.state.depthSource == .depthAnything)
    r.state.switchProject(folder: project, adoptLegacy: false)
    #expect(r.state.wantsNormal && r.state.depthSource == .moge)
  }

  @Test func aPassingFailureDoesNotCallTheModelDamaged() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    r.geometry.failure = Boom()
    ready(r, depth: false, pose: true, normal: true)
    await r.state.create()
    #expect(r.state.normalImage == nil && r.state.poseImage != nil)
    #expect(r.state.normalModelState == .ready && !r.state.showsNormalDownloadButton)
    #expect(r.state.status == L.text(.normalFailed, italian: false))
  }

  @Test func aSecondRunWaitsForTheFirstAndACancelledOneNeverStarts() async throws {
    let r = try await rig(modelReady: true, normalReady: true)
    let gate = DispatchSemaphore(value: 0)
    r.geometry.gate = gate
    ready(r, depth: false, pose: false, normal: true)
    let first = Task { await r.state.create() }
    while r.geometry.received.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    r.state.setImage(data: picture(), name: "b.png")
    let second = Task { await r.state.create() }
    try await Task.sleep(for: .milliseconds(100))
    #expect(r.geometry.received.count == 1, "the second copy of the model is not loaded beside the first")
    r.state.setImage(data: picture(), name: "c.png")  // the second run is stale before it starts
    let third = Task { await r.state.create() }
    try await Task.sleep(for: .milliseconds(50))
    gate.signal()
    gate.signal()
    await first.value
    await second.value
    await third.value
    #expect(r.geometry.received.count == 2, "first and third only")
    #expect(r.state.normalImage != nil && !r.state.isWorking)
  }

  @Test func aDisabledCreateSaysWhatToDownload() async throws {
    let r = try await rig(modelReady: false)
    ready(r, depth: false, pose: false, normal: true)
    #expect(r.state.notice == L.text(.normalMissing, italian: false))
    r.state.select(depth: true, pose: false, normal: false)
    #expect(r.state.notice == L.text(.depthMissing, italian: false))
    r.state.wantsPose = true
    #expect(r.state.notice.isEmpty)
  }

  @Test func moGeIsKnownBeforeTheSlowerChecksEnd() async throws {
    let root = try folder()
    let gate = DispatchSemaphore(value: 0)
    func store(_ name: String, validate: @escaping @Sendable (URL) -> Bool) throws -> DPModelStore {
      let store = DPModelStore(
        folder: root.appendingPathComponent(name), files: [DPModelFile(path: "\(name).mlpackage/f", size: 1, sha256: nil)],
        packageName: "\(name).mlpackage", downloader: FakeDownloader(), compile: { $0 }, validate: validate)
      try FileManager.default.createDirectory(at: store.compiledURL, withIntermediateDirectories: true)
      return store
    }
    let state = DPState(
      store: DPStore(defaults: UserDefaults(suiteName: "dp-order-\(UUID().uuidString)")!),
      models: try store("slow", validate: { _ in gate.wait(); return true }), detector: FakeDetector(people: []),
      makeDepth: { _ in DepthEstimator(model: FakeDepthModel()) }, mogeModels: try store("moge", validate: { _ in true }),
      makeMoGe: { _ in MoGeEstimator(model: FakeGeometryModel()) }, italian: false)
    let refresh = Task { await state.refreshModelState() }
    for _ in 0..<200 where state.normalModelState != .ready { try await Task.sleep(for: .milliseconds(5)) }
    #expect(state.normalModelState == .ready)
    gate.signal()
    await refresh.value
  }

  @Test func aModelAnotherPlugInDownloadedIsNoticedWhenTheTabOpens() async throws {
    let r = try await rig(modelReady: false)
    try await r.models.install { _ in }
    #expect(r.state.modelState == .missing)
    await r.state.noticeNewModels()
    #expect(r.state.modelState == .ready)
  }

  @Test func aModelThatIsAlreadyThereIsNotDownloadedAgain() async throws {
    let r = try await rig(modelReady: false)
    try await r.models.install { _ in }
    let asked = r.downloader.calls.count
    await r.state.downloadModel(.depth)
    #expect(r.downloader.calls.count == asked)
    #expect(r.state.modelState == .ready)
  }

  // MARK: The depth model of the version before

  private func upgradingRig() async throws -> Rig {
    let r = try await rig(modelReady: false)
    let old = r.models.folder.appendingPathComponent("Old.mlmodelc")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("ok".utf8).write(to: old.appendingPathComponent("marker"))
    await r.state.refreshModelState()
    return r
  }

  @Test func theOldDepthModelWorksAndAnUpdateIsOffered() async throws {
    let r = try await upgradingRig()
    #expect(r.state.modelState == .outdated && r.state.depthAvailable && r.state.showsDownloadButton)
    ready(r, depth: true, pose: false, normal: false)
    await r.state.create()
    #expect(r.state.depthImage != nil && r.depthURLs.value == ["Old.mlmodelc"])
    #expect(r.state.status == L.text(.created, italian: false))
    await r.state.downloadModel(.depth)
    #expect(r.state.modelState == .ready && !r.state.showsDownloadButton)
    #expect(!r.models.previousIsPresent())
    await r.state.create()
    #expect(r.depthURLs.value.last == "M.mlmodelc")
  }

  @Test func anUpdateThatFailsLeavesTheOldDepthModelInUse() async throws {
    let r = try await upgradingRig()
    r.downloader.failOn = "Manifest.json"
    await r.state.downloadModel(.depth)
    #expect(r.state.modelState == .outdated && r.state.depthAvailable)
  }

  @Test func theDepthStaysAvailableWhileTheUpdateDownloads() async throws {
    let r = try await upgradingRig()
    let gate = AsyncGate()
    r.downloader.gate = gate
    ready(r, depth: true, pose: false, normal: false)
    let download = Task { await r.state.downloadModel(.depth) }
    while r.downloader.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    #expect(r.state.depthAvailable && r.state.canCreate)
    r.state.cancelDownload(.depth)
    await gate.release()
    await download.value
    #expect(r.state.modelState == .outdated, "a cancelled update is not a missing model")
  }
}
