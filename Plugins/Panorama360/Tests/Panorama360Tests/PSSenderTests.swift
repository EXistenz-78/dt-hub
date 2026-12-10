import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import Panorama360

@MainActor
@Suite("Sender")
struct PSSenderTests {
  /// A state in an open project with one visible sticker, and a folder to exchange pictures through.
  func readyState() -> (PSState, temp: URL) {
    let state = PSState(italian: false)
    state.switchProject(folder: TestImages.tempFolder())
    let temp = TestImages.tempFolder()
    state.apply(context: Data(#"{"type":"context","model":"flux_2_klein_base_9b_i8x.ckpt","customServer":true,"tempFolder":"\#(temp.path)"}"#.utf8))
    let sticker = Sticker(name: "s", file: "s.png")
    state.mutate { $0.stickers = [sticker]; $0.description = "a quiet harbour at dawn" }
    state.setImage(TestImages.solid(60, 40, 200, 50, 50), for: sticker.id)
    return (state, temp)
  }

  @MainActor final class Capture {
    var bodies: [[String: Any]] = []
    var answer: [String: Any]? = ["type": "ok", "conflicts": 0]
    func contribute(_ body: [String: Any]) async -> [String: Any]? {
      bodies.append(body)
      return answer
    }
  }

  private func step(_ body: [String: Any]) throws -> [String: Any] {
    let pipeline = try #require(body["pipeline"] as? [String: Any])
    let steps = try #require(pipeline["steps"] as? [[String: Any]])
    #expect(steps.count == 1)
    return try #require(steps.first)
  }

  private func canvasPath(_ body: [String: Any]) throws -> String {
    let start = try #require(try step(body)["startImage"] as? [String: Any])
    return try #require(start["path"] as? String)
  }

  @Test func pipelineBodyHasOneSeamlessStepWithTheCanvas() throws {
    let body = PSSender.pipelineBody(startImage: URL(fileURLWithPath: "/tmp/x.png"), description: "d", mode: .normal)
    let step = try step(body)
    #expect(step["seamless"] as? String == "leftRight" && step["strength"] as? Double == 1 && step["title"] as? String == "Panorama")
    let size = try #require(step["size"] as? [String: Any])
    #expect(size["width"] as? Int == 2048 && size["height"] as? Int == 1024)
    let start = try #require(step["startImage"] as? [String: Any])
    #expect(start["path"] as? String == "/tmp/x.png" && start["name"] as? String == PSSender.startImageName)
  }

  @Test func theStepNamesThePresetOfTheModeAndTheDescriptionTrimmed() throws {
    let normal = try step(PSSender.pipelineBody(startImage: URL(fileURLWithPath: "/tmp/x.png"), description: "  a quiet harbour \n", mode: .normal))
    #expect(normal["preset"] as? String == "PAN · 360 ERP" && (normal["fields"] as? [String: Any])?["prompt"] as? String == "a quiet harbour")
    let fast = try step(PSSender.pipelineBody(startImage: URL(fileURLWithPath: "/tmp/x.png"), description: "  ", mode: .fast))
    #expect(fast["preset"] as? String == "PAN · 360 ERP Fast" && (fast["fields"] as? [String: Any])?["prompt"] as? String == "", "an empty prompt is still sent")
  }

  /// The app runs a plug-in's pass with the TAB's model and strength (it reads neither from the step), so, like the official
  /// plug-in, the message also carries the preset (model, LoRA, trigger), the start image and a strength of 1 at the top: with
  /// a strength left over in the tab the green of the canvas is never replaced, and without the preset the LoRA does not act.
  @Test func theTabIsSetLikeTheOfficialPluginDoes() throws {
    let url = URL(fileURLWithPath: "/tmp/x.png")
    let normal = PSSender.pipelineBody(startImage: url, description: "d", mode: .normal)
    #expect(normal["preset"] as? String == "PAN · 360 ERP" && normal["strength"] as? Double == 1)
    let start = try #require(normal["startImage"] as? [String: Any])
    #expect(start["path"] as? String == "/tmp/x.png" && start["name"] as? String == PSSender.startImageName)
    #expect(PSSender.pipelineBody(startImage: url, description: "d", mode: .fast)["preset"] as? String == "PAN · 360 ERP Fast")
  }

  /// The size chosen in the plug-in goes to the step and, as `fields`, to the top of the message: the app takes the pass's size from the
  /// tab, and the official plug-in sets it there the same way.
  @Test func theChosenSizeGoesToTheStepAndToTheTabFields() throws {
    let size = PSSize(width: 4096, height: 2048)
    let body = PSSender.pipelineBody(startImage: URL(fileURLWithPath: "/tmp/x.png"), description: "d", mode: .normal, size: size)
    let fields = try #require(body["fields"] as? [String: Any])
    #expect(fields["width"] as? Int == 4096 && fields["height"] as? Int == 2048)
    let stepSize = try #require(try step(body)["size"] as? [String: Any])
    #expect(stepSize["width"] as? Int == 4096 && stepSize["height"] as? Int == 2048)
    let standard = PSSender.pipelineBody(startImage: URL(fileURLWithPath: "/tmp/x.png"), description: "d", mode: .normal)
    #expect((standard["fields"] as? [String: Any])?["width"] as? Int == 2048)
  }

  @Test func sendDrawsTheCanvasAtTheChosenSize() async throws {
    let (state, _) = readyState()
    state.mutate { $0.size = PSSize(width: 3072, height: 1536) }
    let capture = Capture()
    await state.send(contribute: capture.contribute)
    let path = try canvasPath(capture.bodies[0])
    let source = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 3072 && image.height == 1536)
    let fields = try #require(capture.bodies[0]["fields"] as? [String: Any])
    #expect(fields["width"] as? Int == 3072 && fields["height"] as? Int == 1536)
  }

  @Test func theRunButtonNameSaysSeamless() throws {
    let body = PSSender.pipelineBody(startImage: URL(fileURLWithPath: "/tmp/x.png"), description: "d", mode: .normal)
    let pipeline = try #require(body["pipeline"] as? [String: Any])
    #expect((pipeline["name"] as? String)?.hasSuffix("Seamless") == true)
  }

  /// Any other server ignores the tiling: the canvas goes to the tab the plain way (no pipeline, and ours taken back), and the
  /// notice says to close the seam with «Fix the seam».
  @Test func sendWithoutDTHubsServerSendsThePlainWayAndSaysToFixTheSeam() async throws {
    for flag in ["", #","customServer":false"#] {
      let (state, temp) = readyState()
      state.apply(context: Data(#"{"type":"context","tempFolder":"\#(temp.path)"\#(flag)}"#.utf8))
      let capture = Capture()
      await state.send(contribute: capture.contribute)
      let body = try #require(capture.bodies.first)
      #expect(capture.bodies.count == 1 && state.error == nil && state.hasSent, "\(flag)")
      #expect(body["pipeline"] is NSNull, "\(flag)")
      #expect(body["preset"] as? String == "PAN · 360 ERP" && body["strength"] as? Double == 1 && body["startImage"] != nil)
      let fields = try #require(body["fields"] as? [String: Any])
      #expect(fields["width"] as? Int == 2048 && fields["height"] as? Int == 1024 && fields["prompt"] as? String == "a quiet harbour at dawn")
      #expect(state.notice == state.text(.sentPlain), "\(flag)")
    }
  }

  @Test func sendWithDTHubsServerLeavesNoPlainNotice() async {
    let (state, _) = readyState()
    state.notice = state.text(.sentPlain)
    await state.send(contribute: Capture().contribute)
    #expect(state.notice == nil)
  }

  @Test func sendWritesA2048x1024PNGAndContributesOnce() async throws {
    let (state, _) = readyState()
    let capture = Capture()
    await state.send(contribute: capture.contribute)
    #expect(capture.bodies.count == 1 && state.error == nil && state.hasSent)
    let path = try canvasPath(capture.bodies[0])
    let source = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 2048 && image.height == 1024)
    #expect(TestImages.pixel(image, 1024, 512).r > 150 && TestImages.pixel(image, 5, 5).g == 255)
  }

  @Test func aSecondSendOverwritesTheSameCanvasFile() async throws {
    let (state, _) = readyState()
    let capture = Capture()
    await state.send(contribute: capture.contribute)
    let sticker = state.doc.stickers[0]
    state.setImage(TestImages.solid(60, 40, 10, 10, 220), for: sticker.id)
    await state.send(contribute: capture.contribute)
    #expect(capture.bodies.count == 2)
    let first = try canvasPath(capture.bodies[0])
    let second = try canvasPath(capture.bodies[1])
    #expect(first == second, "the same file is replaced")
    let source = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: second) as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(TestImages.pixel(image, 1024, 512).b > 150, "the canvas is the new one")
  }

  @Test func problemsFromTheAppBecomeTheErrorBox() async {
    let (state, _) = readyState()
    let capture = Capture()
    capture.answer = ["type": "ok", "problems": ["preset: there is no preset named “PAN · 360 ERP”."]]
    await state.send(contribute: capture.contribute)
    #expect(state.error?.contains("PAN · 360 ERP") == true && !state.hasSent)
  }

  @Test func anErrorAnswerAndNoAnswerAreShown() async {
    let (state, _) = readyState()
    let capture = Capture()
    capture.answer = ["type": "error", "text": "The plug-in is not active."]
    await state.send(contribute: capture.contribute)
    #expect(state.error == "The plug-in is not active.")
    capture.answer = nil
    await state.send(contribute: capture.contribute)
    #expect(state.error != nil && state.error != "The plug-in is not active.")
  }

  @Test func sendIsRefusedWithoutVisibleStickers() async {
    let (state, _) = readyState()
    state.update(state.doc.stickers[0].id) { $0.visible = false }
    let capture = Capture()
    await state.send(contribute: capture.contribute)
    #expect(capture.bodies.isEmpty && state.error != nil)
  }

  @Test func sendBeforeAProjectWritesNothing() async throws {
    let state = PSState(italian: false)
    let temp = TestImages.tempFolder()
    state.apply(context: Data(#"{"type":"context","tempFolder":"\#(temp.path)"}"#.utf8))
    let sticker = Sticker(name: "s", file: "s.png")
    state.mutate { $0.stickers = [sticker] }
    state.setImage(TestImages.solid(60, 40, 200, 50, 50), for: sticker.id)
    let capture = Capture()
    await state.send(contribute: capture.contribute)
    #expect(capture.bodies.isEmpty && state.error != nil)
    #expect(try FileManager.default.contentsOfDirectory(atPath: temp.path).isEmpty)
  }

  @Test func warningWhenTheModelIsNotBaseAfterTheSend() async {
    let (state, _) = readyState()
    #expect(state.warning == nil)
    await state.send(contribute: Capture().contribute)
    state.apply(context: Data(#"{"type":"context","model":"flux_2_klein_9b_q8p.ckpt","tempFolder":"/tmp"}"#.utf8))
    #expect(state.warning != nil)
    state.apply(context: Data(#"{"type":"context","model":"flux_2_klein_base_9b_i8x.ckpt","tempFolder":"/tmp"}"#.utf8))
    #expect(state.warning == nil)
  }
}
