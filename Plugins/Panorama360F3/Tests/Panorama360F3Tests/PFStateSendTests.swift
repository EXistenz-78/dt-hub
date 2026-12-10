import Foundation
import Testing

@testable import Panorama360F3

@MainActor
struct PFStateSendTests {
  @MainActor final class Recorder {
    var bodies: [[String: Any]] = []
    var answer: [String: Any] = ["type": "ok"]
    var contribute: PFContribute { { [self] body in bodies.append(body); return answer } }
  }

  private func ready(
    images: Int = 2, size: PFSize = PFSize(width: 256, height: 128), customServer: String = #","customServer":true"#
  ) -> (state: PFState, recorder: Recorder, project: URL) {
    let state = PFState(italian: false)
    let project = TestImages.tempFolder()
    state.switchProject(folder: project)
    state.apply(context: Data(#"{"type":"context","tempFolder":"\#(TestImages.tempFolder().path)"\#(customServer)}"#.utf8))
    let folder = TestImages.tempFolder()
    state.addImages((0..<images).map { TestImages.png(width: 40, height: 30, in: folder, name: "r\($0).png") })
    state.mutate { $0.size = size }
    return (state, Recorder(), project)
  }

  private func json(_ data: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:] }

  private func message(_ object: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: object)) ?? Data() }

  @Test func sendProposesAGuidedPipelineOfOnePassThatTilesLeftRight() async throws {
    let (state, recorder, _) = ready()
    await state.send(contribute: recorder.contribute)
    #expect(state.error == nil)
    let body = try #require(recorder.bodies.first)
    let pipeline = try #require(body["pipeline"] as? [String: Any])
    #expect(pipeline["guided"] as? Bool == true && pipeline["passes"] as? Int == 1)
    let estimate = try #require(pipeline["estimate"] as? [String: Any])
    #expect(estimate["preset"] as? String == "PANO F3" && estimate["seamless"] as? String == "leftRight")
    #expect((pipeline["name"] as? String)?.hasSuffix("Seamless") == true, "the Run button must say it is seamless")
  }

  /// Any other server ignores the tiling: the same one pass, without it and without «Seamless» on the Run button.
  @Test func sendWithoutDTHubsServerProposesThePlainPassAndSaysToFixTheSeam() async throws {
    for flag in ["", #","customServer":false"#] {
      let (state, recorder, _) = ready(customServer: flag)
      state.presetsFolder = TestImages.tempFolder()
      await state.send(contribute: recorder.contribute)
      #expect(state.error == nil && state.session != nil, "\(flag)")
      let pipeline = try #require(recorder.bodies.first?["pipeline"] as? [String: Any])
      #expect(pipeline["passes"] as? Int == 1 && pipeline["name"] as? String == "Pano 360 F3", "\(flag)")
      #expect((pipeline["estimate"] as? [String: Any])?["seamless"] == nil, "\(flag)")
      #expect(state.notice == state.text(.pipelineReadyPlain), "\(flag)")
    }
  }

  @Test func theModelNoteDoesNotHideThatThePlainPassLeavesTheSeamOpen() async throws {
    let (state, recorder, _) = ready(customServer: "")
    let presets = TestImages.tempFolder()
    try Data(#"{"model":"flux_3_klein_q8p.ckpt"}"#.utf8).write(to: presets.appendingPathComponent("PANO F3.json"))
    state.presetsFolder = presets
    await state.send(contribute: recorder.contribute)
    #expect(state.notice?.contains("flux_3_klein_q8p") == true && state.notice?.contains(state.text(.pipelineReadyPlain)) == true)
  }

  @Test func thePlainRunSendsThePanoramaSayingTheSeamIsOpen() async throws {
    let (state, recorder, _) = ready(customServer: "")
    await state.send(contribute: recorder.contribute)
    let url = TestImages.writePNG(TestImages.coordinates(width: 256, height: 128), to: TestImages.tempFolder().appendingPathComponent("p.png"))
    _ = await state.sessionNext(message(["index": 1]))
    await state.sessionEnded(message(["reason": "finished", "previous": ["path": url.path, "width": 256, "height": 128]]), contribute: recorder.contribute)
    let result = try #require(recorder.bodies.last?["result"] as? [String: Any])
    #expect(result["description"] as? String == state.text(.resultRaw))
    #expect(state.notice == state.text(.runDonePlain))
  }

  @Test func sendFailsWithAnErrorWhenAnImageFileIsMissing() async {
    let (state, recorder, project) = ready()
    try? FileManager.default.removeItem(at: project.appendingPathComponent(state.doc.images[0].file))
    await state.send(contribute: recorder.contribute)
    #expect(recorder.bodies.isEmpty)
    #expect(state.error?.contains("r0.png") == true)
  }

  @Test func sendFailsWithAnErrorWhenAnImageFileIsUnreadable() async throws {
    let (state, recorder, project) = ready()
    try Data("not a picture".utf8).write(to: project.appendingPathComponent(state.doc.images[1].file))
    await state.send(contribute: recorder.contribute)
    #expect(recorder.bodies.isEmpty)
    #expect(state.error?.contains("r1.png") == true)
  }

  @Test func sendWithNoVisibleImageDoesNothing() async {
    let (state, recorder, _) = ready(images: 0)
    await state.send(contribute: recorder.contribute)
    #expect(recorder.bodies.isEmpty && state.error != nil)
  }

  @Test func sendShowsTheProblemsTheAppReports() async {
    let (state, recorder, _) = ready()
    recorder.answer = ["type": "ok", "problems": ["preset: PANO F3 is not in the menu"]]
    await state.send(contribute: recorder.contribute)
    #expect(state.error?.contains("PANO F3") == true)
  }

  @Test func sessionNextAnswersPassOneThenDone() async throws {
    let (state, recorder, _) = ready()
    await state.send(contribute: recorder.contribute)
    let one = json(await state.sessionNext(message(["type": "session.next", "index": 1, "count": 1])))
    #expect(one["preset"] as? String == "PANO F3" && one["startImage"] == nil && one["seamless"] as? String == "leftRight")
    let previous = TestImages.writePNG(TestImages.coordinates(width: 256, height: 128), to: TestImages.tempFolder().appendingPathComponent("p.png"))
    let two = json(
      await state.sessionNext(
        message(["type": "session.next", "index": 2, "count": 1, "previous": ["path": previous.path, "width": 256, "height": 128]])))
    #expect(two["done"] as? Bool == true)
  }

  @Test func sessionEndedSendsTheNativePanoramaAndOpensTheViewer() async throws {
    let (state, recorder, _) = ready()
    await state.send(contribute: recorder.contribute)
    _ = await state.sessionNext(message(["type": "session.next", "index": 1, "count": 1]))
    let made = TestImages.writePNG(TestImages.coordinates(width: 256, height: 128), to: TestImages.tempFolder().appendingPathComponent("p.png"))
    recorder.bodies = []
    await state.sessionEnded(
      message(["type": "session.end", "reason": "finished", "previous": ["path": made.path, "width": 256, "height": 128]]),
      contribute: recorder.contribute)
    let result = try #require(recorder.bodies.first?["result"] as? [String: Any])
    let path = try #require(result["path"] as? String)
    #expect(FileManager.default.fileExists(atPath: path))
    #expect(TestImages.size(of: URL(fileURLWithPath: path))?.width == 256)
    #expect(result["description"] as? String == state.text(.resultNative))
    #expect(state.doc.viewerOpen)
  }

  @Test func aStoppedRunSendsNothingAndSaysSo() async throws {
    let (state, recorder, _) = ready()
    await state.send(contribute: recorder.contribute)
    _ = await state.sessionNext(message(["type": "session.next", "index": 1, "count": 1]))
    recorder.bodies = []
    await state.sessionEnded(message(["type": "session.end", "reason": "stopped"]), contribute: recorder.contribute)
    #expect(recorder.bodies.isEmpty && state.error == nil)
    #expect(state.notice == state.text(.runStopped))
  }

  @Test func aWrongSizePictureIsAnErrorNotAResult() async throws {
    let (state, recorder, _) = ready()
    await state.send(contribute: recorder.contribute)
    _ = await state.sessionNext(message(["type": "session.next", "index": 1, "count": 1]))
    let made = TestImages.writePNG(TestImages.coordinates(width: 200, height: 100), to: TestImages.tempFolder().appendingPathComponent("p.png"))
    recorder.bodies = []
    await state.sessionEnded(
      message(["type": "session.end", "reason": "finished", "previous": ["path": made.path, "width": 200, "height": 100]]),
      contribute: recorder.contribute)
    #expect(recorder.bodies.isEmpty && state.error == state.text(.runWrongSize))
  }

  @Test func sessionNextAndEndWithNoSessionAreHarmless() async {
    let state = PFState(italian: false)
    let answer = json(await state.sessionNext(message(["type": "session.next", "index": 1, "count": 2])))
    #expect(answer["done"] as? Bool == true)
    let recorder = Recorder()
    await state.sessionEnded(message(["type": "session.end", "reason": "finished"]), contribute: recorder.contribute)
    #expect(recorder.bodies.isEmpty)
  }
}
