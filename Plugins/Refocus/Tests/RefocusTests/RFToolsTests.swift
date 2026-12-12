import CoreGraphics
import DTHubPluginKit
import Foundation
import Testing

@testable import Refocus

@MainActor
@Suite("RFTools")
struct RFToolsTests {
  let state: RFState
  let root: URL
  let sent = Sent()

  @MainActor
  final class Sent {
    var contributions: [[String: Any]] = []
    var answer: [String: Any]? = ["type": "ok"]
  }

  struct Answer {
    var text: String
    var isError: Bool
    var startsRun: Bool
    var json: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:] }
  }

  init(modelReady: Bool = true, active: Bool = true) throws {
    root = FileManager.default.temporaryDirectory.appendingPathComponent("rftools-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let models = RFModelStore(folder: root.appendingPathComponent("model"), compile: { $0 }, validate: { _ in true })
    if modelReady { try FileManager.default.createDirectory(at: models.compiledURL, withIntermediateDirectories: true) }
    state = RFState(
      models: models,
      estimate: { _ in
        var near = [Float](repeating: 0, count: 8 * 6)
        for y in 0..<6 { for x in 0..<8 { near[y * 8 + x] = Float(x) / 7 } }
        return RFDepthMap(width: 8, height: 6, near: near)
      },
      render: { image, _, _, _ in image })
    state.refreshModelState()
    state.tempFolder = root.path
    state.active = active
  }

  func picture(width: Int = 300, height: Int = 200, name: String = "pic.png") throws -> String {
    let url = root.appendingPathComponent(name)
    try RFImageTests.png(width: width, height: height, orientation: 1).write(to: url)
    return url.path
  }

  func call(_ tool: String, _ arguments: [String: Any] = [:]) async -> Answer {
    let body: [String: Any] = ["type": "tool.call", "tool": tool, "arguments": arguments]
    let call = DTHubToolCall(try! JSONSerialization.data(withJSONObject: body))!
    let answer = await RFTools.handle(
      call, state: state,
      connection: RFTools.Connection(contribute: { [sent] message in
        sent.contributions.append(message)
        return sent.answer
      }))
    let object = try! JSONSerialization.jsonObject(with: answer) as! [String: Any]
    return Answer(
      text: object["text"] as? String ?? "", isError: object["isError"] as? Bool ?? false,
      startsRun: object["startsRun"] as? Bool ?? false)
  }

  @Test func noToolStartsARunOrGenerates() {
    for tool in RFTools.declarations {
      #expect(tool.level != .generate, "\(tool.name)")
    }
    #expect(RFTools.declarations.map(\.name) == ["get_status", "set_source", "set_depth_model", "set_focus", "set_depth_curve", "set_blur_curve", "set_lens", "render", "save"])
    #expect(RFTools.declarations.first { $0.name == "get_status" }?.level == .read)
  }

  @Test func theStatusDescribesTheCardWithoutAPicture() async throws {
    let answer = await call("get_status")
    #expect(!answer.isError)
    let json = answer.json
    #expect(json["hasPicture"] as? Bool == false)
    #expect(json["model"] as? String == "ready")
    #expect(json["blurCurve"] as? String == "-63:100, -32:100, -4:0, 4:0, 32:100, 63:100")
    #expect(json["depthCurve"] as? String == "0:0, 100:100")
  }

  @Test func theSourceIsOpenedAndTheStatusSaysIt() async throws {
    let answer = await call("set_source", ["image": try picture(width: 300, height: 200)])
    #expect(!answer.isError, Comment(rawValue: answer.text))
    let picture = try #require(answer.json["picture"] as? [String: Any])
    #expect(picture["width"] as? Int == 300 && picture["height"] as? Int == 200 && picture["name"] as? String == "pic.png")
    let status = await call("get_status").json
    #expect(status["hasPicture"] as? Bool == true && status["depthReady"] as? Bool == true)
  }

  @Test func aSourceThatIsNotAPictureIsAnError() async throws {
    let url = root.appendingPathComponent("a.txt")
    try Data("hi".utf8).write(to: url)
    #expect(await call("set_source", ["image": url.path]).isError)
    #expect(await call("set_source", ["image": "/nonexistent/x.png"]).isError)
    #expect(await call("set_source").isError)
  }

  @Test func aSourceWithoutTheModelIsAnErrorThatDoesNotDownload() async throws {
    let tools = try RFToolsTests(modelReady: false)
    let answer = await tools.call("set_source", ["image": try tools.picture()])
    #expect(answer.isError)
    #expect(answer.text.contains("670 MB"))
    #expect(tools.state.original == nil)
    #expect(tools.state.modelState == .missing, "no tool starts a download")
  }

  @Test func theFocusIsSetAndReported() async throws {
    _ = await call("set_source", ["image": try picture()])
    let answer = await call("set_focus", ["x": 0.25, "y": 0.75])
    #expect(!answer.isError)
    #expect(state.focus == CGPoint(x: 0.25, y: 0.75))
    #expect(answer.json["focus"] as? [String: Double] == ["x": 0.25, "y": 0.75])
  }

  @Test func theFocusOutsideTheRangeIsAnError() async throws {
    _ = await call("set_source", ["image": try picture()])
    for arguments: [String: Any] in [["x": 1.5, "y": 0.5], ["x": 0.5, "y": -0.1], ["x": 0.5], ["y": 0.5], ["x": "a", "y": 0.5]] {
      #expect(await call("set_focus", arguments).isError, Comment(rawValue: "\(arguments)"))
    }
    #expect(state.focus == CGPoint(x: 0.5, y: 0.5), "a refused call changes nothing")
  }

  @Test func theFocusWithoutAPictureIsAnError() async {
    #expect(await call("set_focus", ["x": 0.5, "y": 0.5]).isError)
  }

  @Test func theBlurCurveIsSetFromItsPointsAndReset() async throws {
    _ = await call("set_source", ["image": try picture()])
    let answer = await call("set_blur_curve", ["points": "-63:100, 0:0, 63:50"])
    #expect(!answer.isError, Comment(rawValue: answer.text))
    #expect(state.blurCurve.value(63) == 0.5 && answer.json["blurCurve"] as? String == "-63:100, 0:0, 63:50")
    for value: Any in ["0:0", "-80:0, 0:0", "0:0, 1:300", "abc", ""] {
      #expect(await call("set_blur_curve", ["points": value]).isError)
    }
    #expect(await call("set_blur_curve").isError)
    #expect(state.blurCurve.value(63) == 0.5, "a bad curve changes nothing")
    #expect(!(await call("set_blur_curve", ["points": "default"])).isError)
    #expect(state.blurCurve == .defaultBlur)
  }

  @Test func theLensIsSetOneValueAtATimeAndReset() async throws {
    _ = await call("set_source", ["image": try picture()])
    var answer = await call("set_lens", ["blades": 6, "max_blur": 40])
    #expect(!answer.isError, Comment(rawValue: answer.text))
    #expect(state.lens == RFLens(maxBlur: 40, blades: 6))
    answer = await call("set_lens", ["cat_eye": 0.5, "highlights": 1, "rotation": 15])
    #expect(state.lens == RFLens(maxBlur: 40, blades: 6, rotation: 15, catEye: 0.5, highlights: 1), "what is left out stays")
    let told = try #require(answer.json["lens"] as? [String: Any])
    #expect(told["blades"] as? Int == 6 && told["max_blur"] as? Double == 40 && told["cat_eye"] as? Double == 0.5)
    #expect(!(await call("set_lens", ["blades": 0])).isError)
    #expect(state.lens.blades == 0)
    #expect(!(await call("set_lens", ["reset": true])).isError)
    #expect(state.lens == RFLens())
  }

  @Test func aLensOutOfRangeChangesNothing() async throws {
    _ = await call("set_source", ["image": try picture()])
    let bad: [[String: Any]] = [
      [:], ["max_blur": 8], ["max_blur": 65], ["blades": 4], ["blades": 10], ["blades": 6.5], ["rotation": 361],
      ["cat_eye": 1.5], ["highlights": -0.1], ["cat_eye": "a lot"], ["blades": 6, "max_blur": 100],
    ]
    for arguments in bad { #expect(await call("set_lens", arguments).isError, "\(arguments)") }
    #expect(state.lens == RFLens())
  }

  @Test func renderMakesTheBlurACurveChangeLeftToBeMade() async throws {
    _ = await call("set_source", ["image": try picture()])
    state.setMode(.depthMap)
    state.setBlurCurve(.identity)
    #expect(state.previewIsStale)
    #expect(!(await call("render")).isError)
    #expect(!state.previewIsStale)
  }

  @Test func theDepthCurveIsSetFromItsPointsAndRendered() async throws {
    _ = await call("set_source", ["image": try picture()])
    state.setMode(.depthMap)
    let answer = await call("set_depth_curve", ["points": "0:100, 100:0"])
    #expect(!answer.isError, Comment(rawValue: answer.text))
    #expect(state.depthCurve.value(0) == 1 && answer.json["depthCurve"] as? String == "0:100, 100:0")
    #expect(state.mode == .depthMap, "a tool does not change what the card shows")
    #expect(await call("set_depth_curve", ["points": "0:0, 120:100"]).isError)
    #expect(!(await call("set_depth_curve", ["points": "default"])).isError)
    #expect(state.depthCurve == .identity)
  }

  @Test func renderWithoutAPictureIsAnError() async {
    #expect(await call("render").isError)
  }

  @Test func renderAnswersTheSizeOfThePreview() async throws {
    _ = await call("set_source", ["image": try picture(width: 300, height: 200)])
    let answer = await call("render")
    #expect(!answer.isError, Comment(rawValue: answer.text))
    let preview = try #require(answer.json["preview"] as? [String: Any])
    #expect(preview["width"] as? Int == 300 && preview["height"] as? Int == 200)
  }

  @Test func saveSendsTheResultToTheApp() async throws {
    _ = await call("set_source", ["image": try picture(width: 64, height: 48)])
    let answer = await call("save")
    #expect(!answer.isError, Comment(rawValue: answer.text))
    let result = try #require(sent.contributions.first?["result"] as? [String: Any])
    #expect(result["name"] as? String == "Refocus")
    #expect(answer.json["savedToResults"] as? Bool == true)
    #expect(answer.json["savedToDesktop"] as? Bool == false)
  }

  @Test func saveWithoutAPictureIsAnError() async {
    #expect(await call("save").isError)
    #expect(sent.contributions.isEmpty)
  }

  @Test func aProblemFromTheAppIsAnError() async throws {
    _ = await call("set_source", ["image": try picture(width: 64, height: 48)])
    sent.answer = ["problems": ["no room"]]
    let answer = await call("save")
    #expect(answer.isError && answer.text.contains("no room"))
  }

  @Test func anInactivePluginRefusesEverything() async throws {
    let tools = try RFToolsTests(active: false)
    #expect(await tools.call("get_status").isError)
    #expect(await tools.call("set_focus", ["x": 0.5, "y": 0.5]).isError)
  }

  @Test func anUnknownToolIsUnsupported() async {
    let body: [String: Any] = ["type": "tool.call", "tool": "nope", "arguments": [:]]
    let call = DTHubToolCall(try! JSONSerialization.data(withJSONObject: body))!
    let answer = await RFTools.handle(call, state: state, connection: RFTools.Connection(contribute: { _ in nil }))
    #expect(DTHubMessage.type(of: answer) == "unsupported")
  }

  @Test func theDepthModelIsChosenByName() async throws {
    let answer = await call("set_depth_model", ["model": "moge"])
    #expect(!answer.isError, Comment(rawValue: answer.text))
    #expect(state.depthSource == .moge)
    #expect(answer.json["depthModel"] as? String == "moge")
    #expect(!(await call("set_depth_model", ["model": "depth_anything"])).isError)
    #expect(state.depthSource == .depthAnything)
  }

  @Test func anUnknownDepthModelIsAnErrorAndChangesNothing() async {
    for value: Any in ["midas", "", 3] {
      #expect(await call("set_depth_model", ["model": value]).isError)
    }
    #expect(await call("set_depth_model").isError)
    #expect(state.depthSource == .depthAnything)
  }

  @Test func theStatusNamesTheChosenModelAndBothStates() async throws {
    _ = await call("set_depth_model", ["model": "moge"])
    let json = await call("get_status").json
    #expect(json["depthModel"] as? String == "moge")
    let models = try #require(json["models"] as? [String: String])
    #expect(models["depth_anything"] == "ready" && models["moge"] == "missing")
    #expect(json["model"] as? String == "missing", "'model' is the state of the chosen one")
  }

  @Test func aMoGeSourceWithoutItsModelIsAnErrorThatDoesNotDownload() async throws {
    _ = await call("set_depth_model", ["model": "moge"])
    let answer = await call("set_source", ["image": try picture()])
    #expect(answer.isError)
    #expect(answer.text.contains("MoGe-3") && answer.text.contains("non-commercial"))
    #expect(state.original == nil)
  }
}
