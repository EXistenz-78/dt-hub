import AppKit
import CoreGraphics
import Foundation
import HubCore
import HubKit
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import PluginHost

/// Loads a REAL built plug-in bundle and calls its tools through the real message channel. Skipped unless the environment names
/// a bundle: `DTHUB_TU_BUNDLE=/path/TiledUpscale.dthubplugin swift test --filter RealPluginToolsTests` (the bundle comes from
/// `Plugins/TiledUpscale/Scripts/build.sh`).
@MainActor
struct RealPluginToolsTests {
  nonisolated static let bundlePath = ProcessInfo.processInfo.environment["DTHUB_TU_BUNDLE"]

  func call(_ plugin: any LoadedPlugin, _ tool: String, _ arguments: [String: Any] = [:]) async throws -> [String: Any] {
    let body = try JSONSerialization.data(withJSONObject: ["type": "tool.call", "tool": tool, "arguments": arguments])
    let answer = try #require(await plugin.send(body))
    return try #require(try JSONSerialization.jsonObject(with: answer) as? [String: Any])
  }

  @Test(.enabled(if: RealPluginToolsTests.bundlePath != nil))
  func theRealTiledUpscaleBundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.bundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.tiledupscale")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "get_options", "prepare_upscale", "upscale"])
    #expect(tools.map(\.level.rawValue) == ["read", "read", "edit", "generate"])
    #expect(tools.last?.parameters.first { $0.name == "image" }?.format == "image")
    #expect(tools.allSatisfy { $0.families == ["flux2_9b", "flux3_5b", "qwen_image_2.1"] })

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tu-real-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "flux.ckpt", "family": "flux2_9b", "tempFolder": folder.path,
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let options = try await call(plugin, "get_options")
    #expect(options["type"] as? String == "tool.result" && options["isError"] == nil)
    #expect((options["text"] as? String)?.contains("TUP · FLUX.2 klein 9B") == true)

    // A picture of 1000×1000 → 1984×1984 at 2×: the plug-in prepares and asks the app to run.
    let space = CGColorSpaceCreateDeviceRGB()
    let context2 = try #require(
      CGContext(data: nil, width: 1000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context2.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
    context2.fill(CGRect(x: 0, y: 0, width: 1000, height: 1000))
    let png = folder.appendingPathComponent("p.png")
    let destination = try #require(CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context2.makeImage()), nil)
    #expect(CGImageDestinationFinalize(destination))

    let ran = try await call(plugin, "upscale", ["image": png.path, "factor": 2])
    #expect(ran["isError"] == nil && ran["startsRun"] as? Bool == true, Comment(rawValue: "\(ran)"))
    let sent = host.received.compactMap { PluginContribution(message: $0.message)?.pipeline }
    let pipeline = try #require(sent.last)
    #expect(pipeline.guided != nil && pipeline.passCount > 1)
    let refused = try await call(plugin, "prepare_upscale", ["factor": 3])
    #expect(refused["isError"] as? Bool == true)
  }

  nonisolated static let batchPlusBundlePath = ProcessInfo.processInfo.environment["DTHUB_BP_BUNDLE"]

  /// `DTHUB_BP_BUNDLE=/path/BatchPlus.dthubplugin swift test --filter RealPluginToolsTests` (from `Plugins/BatchPlus/Scripts/build.sh`).
  @Test(.enabled(if: RealPluginToolsTests.batchPlusBundlePath != nil))
  func theRealBatchPlusBundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.batchPlusBundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.batchplus")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "set_batch", "start_batch"])
    #expect(tools.map(\.level.rawValue) == ["read", "edit", "generate"])
    #expect(tools.allSatisfy { $0.families == nil })

    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "m.ckpt", "tempFolder": NSTemporaryDirectory(),
      "parameters": ["width": 832, "height": 1216, "steps": 8, "guidanceScale": 1.5, "seed": 99, "shift": 3],
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil)
    let set = try await call(plugin, "set_batch", ["passes": 3, "steps_increment": 4])
    #expect(set["isError"] == nil && set["startsRun"] == nil, Comment(rawValue: "\(set)"))
    let ran = try await call(plugin, "start_batch")
    #expect(ran["isError"] == nil && ran["startsRun"] as? Bool == true, Comment(rawValue: "\(ran)"))
    let sent = host.received.compactMap { PluginContribution(message: $0.message)?.pipeline }
    #expect(try #require(sent.last).passCount == 3)
    let refused = try await call(plugin, "set_batch", ["passes": 99])
    #expect(refused["isError"] as? Bool == true)

    // The LoRAs and the scheduler of each pass, read by the app from the pipeline the bundle sends.
    let choices = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "m.ckpt", "family": "krea_2", "schedulerField": true, "tempFolder": NSTemporaryDirectory(),
      "parameters": ["steps": 8, "seed": 99, "scheduler": 0],
      "loraCatalog": [["file": "a.ckpt", "name": "A", "family": "krea_2", "trigger": "word", "weight": 0.8]],
    ])
    _ = await plugin.send(choices)
    let chosen = try await call(
      plugin, "start_batch",
      ["reset": true, "passes": 2, "schedulers": "4", "pass_loras": #"[{"pass":2,"file":"a.ckpt"}]"#])
    #expect(chosen["isError"] == nil, Comment(rawValue: "\(chosen)"))
    let pipelines = host.received.compactMap { PluginContribution(message: $0.message)?.pipeline }
    let last = try #require(pipelines.last)
    #expect(last.steps.map { $0.fields.values[.scheduler] } == [.int(4), .int(0)])
    #expect(last.steps[0].loras.isEmpty)
    #expect(last.steps[1].loras.map(\.file) == ["a.ckpt"] && last.steps[1].loras.first?.trigger == "word")
  }

  nonisolated static let characterSheetBundlePath = ProcessInfo.processInfo.environment["DTHUB_CS_BUNDLE"]

  /// `DTHUB_CS_BUNDLE=/path/CharacterSheet.dthubplugin swift test --filter RealPluginToolsTests` (from `Plugins/CharacterSheet/Scripts/build.sh`).
  @Test(.enabled(if: RealPluginToolsTests.characterSheetBundlePath != nil))
  func theRealCharacterSheetBundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.characterSheetBundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.charactersheet")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "prepare_sheet"])
    #expect(tools.map(\.level.rawValue) == ["read", "edit"])
    #expect(tools.last?.parameters.first { $0.name == "image" }?.format == "image")
    #expect(plugin.manifest.families == ["qwen_image_2.1"])

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cs-real-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "qwen.ckpt", "family": "qwen_image_2.1", "tempFolder": folder.path,
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil, Comment(rawValue: "\(status)"))
    // Not a real preparation: the plug-in keeps its choices in the user's own data folder, which a test must not change.
    let refused = try await call(plugin, "prepare_sheet", ["kind": "bogus"])
    #expect(refused["isError"] as? Bool == true)
  }

  nonisolated static let sphereLightBundlePath = ProcessInfo.processInfo.environment["DTHUB_SL_BUNDLE"]

  /// `DTHUB_SL_BUNDLE=/path/SphereLight.dthubplugin swift test --filter RealPluginToolsTests` (from `Plugins/SphereLight/Scripts/build.sh`).
  @Test(.enabled(if: RealPluginToolsTests.sphereLightBundlePath != nil))
  func theRealSphereLightBundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.sphereLightBundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.spherelight")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "set_light", "remove_light", "send_sphere", "match_light"])
    #expect(tools.map(\.level.rawValue) == ["read", "edit", "edit", "edit", "generate"])

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sl-real-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "klein.ckpt", "family": "flux2_9b", "tempFolder": folder.path,
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil, Comment(rawValue: "\(status)"))
    let ran = try await call(plugin, "match_light")
    #expect(ran["isError"] == nil && ran["startsRun"] as? Bool == true, Comment(rawValue: "\(ran)"))
    let sent = host.received.compactMap { PluginContribution(message: $0.message)?.pipeline }
    #expect(try #require(sent.last).passCount == 1)
    let refused = try await call(plugin, "set_light", ["light": 9])
    #expect(refused["isError"] as? Bool == true)
  }

  nonisolated static let flux3EditingBundlePath = ProcessInfo.processInfo.environment["DTHUB_FE_BUNDLE"]

  /// `DTHUB_FE_BUNDLE=/path/Flux3Editing.dthubplugin swift test --filter RealPluginToolsTests` (from `Plugins/Flux3Editing/Scripts/build.sh`).
  /// The plug-in's choices go to the test process's own defaults, never to the user's project.
  @Test(.enabled(if: RealPluginToolsTests.flux3EditingBundlePath != nil))
  func theRealFlux3EditingBundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.flux3EditingBundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.flux3editing")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "set_prompt_text", "set_element", "remove_element", "clear_edit", "improve_prompt", "undo_improve", "send_prompt"])
    #expect(tools.allSatisfy { $0.level.rawValue != "generate" })
    #expect(plugin.manifest.families == ["flux3_5b"])

    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "flux3.ckpt", "family": "flux3_5b", "tempFolder": NSTemporaryDirectory(), "startImage": "/nonexistent/start.png",
      "parameters": ["width": 1024, "height": 1024],
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil, Comment(rawValue: "\(status)"))
    _ = try await call(plugin, "clear_edit")
    let added = try await call(plugin, "set_element", ["id": "lamp", "kind": "new", "tgt_bbox": "[500, 300, 700, 500]", "description": "A lamp."])
    #expect(added["isError"] == nil, Comment(rawValue: "\(added)"))
    let sent = try await call(plugin, "send_prompt")
    #expect(sent["isError"] == nil && sent["startsRun"] == nil, Comment(rawValue: "\(sent)"))
    #expect(!host.received.isEmpty)
    let refused = try await call(plugin, "set_element", ["id": "bad", "kind": "new", "tgt_bbox": "[0, 0, 5, 5]"])
    #expect(refused["isError"] as? Bool == true)
    _ = try await call(plugin, "clear_edit")
  }

  nonisolated static let panorama360BundlePath = ProcessInfo.processInfo.environment["DTHUB_P3_BUNDLE"]

  /// `DTHUB_P3_BUNDLE=/path/Panorama360.dthubplugin swift test --filter RealPluginToolsTests` (from `Plugins/Panorama360/Scripts/build.sh`).
  /// No project is opened and no sticker is added, so nothing of the user's is touched.
  @Test(.enabled(if: RealPluginToolsTests.panorama360BundlePath != nil))
  func theRealPanorama360BundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.panorama360BundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.panorama360")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "add_sticker", "set_sticker", "remove_sticker", "clear_stickers", "set_description", "improve_description", "undo_improve", "send_panorama", "fix_seam"])
    #expect(tools.map(\.level.rawValue) == ["read"] + Array(repeating: "edit", count: 8) + ["generate"])
    #expect(plugin.manifest.families == ["flux2_9b", "flux2_4b"])

    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "flux_2_klein_base_9b_i8x.ckpt", "family": "flux2_9b", "tempFolder": NSTemporaryDirectory(),
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil, Comment(rawValue: "\(status)"))
    let refused = try await call(plugin, "set_sticker", ["sticker": 1])
    #expect(refused["isError"] as? Bool == true)
    let noSeam = try await call(plugin, "fix_seam")
    #expect(noSeam["isError"] as? Bool == true && noSeam["startsRun"] == nil)
  }

  nonisolated static let qwenInpaintingBundlePath = ProcessInfo.processInfo.environment["DTHUB_QI_BUNDLE"]

  /// `DTHUB_QI_BUNDLE=/path/QwenInpainting.dthubplugin swift test --filter RealPluginToolsTests` (from `Plugins/QwenInpainting/Scripts/build.sh`).
  /// Before the first `project` message the plug-in keeps its state in memory: nothing of the user's is touched.
  @Test(.enabled(if: RealPluginToolsTests.qwenInpaintingBundlePath != nil))
  func theRealQwenInpaintingBundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.qwenInpaintingBundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.qweninpainting")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "add_mark", "remove_mark", "clear_marks", "undo_mark", "set_card_text", "preview_drawing", "send_drawing"])
    #expect(tools.allSatisfy { $0.level.rawValue != "generate" })
    #expect(plugin.manifest.families == ["qwen_image_2.1"])

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("qi-real-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let space = CGColorSpaceCreateDeviceRGB()
    let canvas = try #require(CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    canvas.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    canvas.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
    let png = folder.appendingPathComponent("start.png")
    let destination = try #require(CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(canvas.makeImage()), nil)
    #expect(CGImageDestinationFinalize(destination))
    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "qwen.ckpt", "family": "qwen_image_2.1", "tempFolder": folder.path, "startImage": png.path,
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil, Comment(rawValue: "\(status)"))
    let added = try await call(plugin, "add_mark", ["tool": "box", "color": "red", "x1": 0.1, "y1": 0.2, "x2": 0.6, "y2": 0.8])
    #expect(added["isError"] == nil, Comment(rawValue: "\(added)"))
    _ = try await call(plugin, "set_card_text", ["tool": "box", "color": "red", "text": "a lamp"])
    let sent = try await call(plugin, "send_drawing")
    #expect(sent["isError"] == nil && sent["startsRun"] == nil, Comment(rawValue: "\(sent)"))
    #expect(!host.received.isEmpty)
    let refused = try await call(plugin, "add_mark", ["tool": "box", "color": "red", "x1": 0.1, "y1": 0.2, "x2": 1.6, "y2": 0.8])
    #expect(refused["isError"] as? Bool == true)
  }

  nonisolated static let panorama360F3BundlePath = ProcessInfo.processInfo.environment["DTHUB_P3F_BUNDLE"]

  /// `DTHUB_P3F_BUNDLE=/path/Panorama360F3.dthubplugin swift test --filter RealPluginToolsTests` (from `Plugins/Panorama360F3/Scripts/build.sh`).
  /// The project is a temporary folder: the user's projects are never touched.
  @Test(.enabled(if: RealPluginToolsTests.panorama360F3BundlePath != nil))
  func theRealPanorama360F3BundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.panorama360F3BundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.panorama360f3")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name).contains("make_panorama") && tools.map(\.name).contains("fix_seam"))
    #expect(tools.filter { $0.level.rawValue == "generate" }.map(\.name) == ["make_panorama", "fix_seam"])
    #expect(plugin.manifest.families == ["flux3_5b"])

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("p3f-real-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let project = try JSONSerialization.data(withJSONObject: ["type": "project", "name": "T", "folder": folder.path, "adoptLegacy": false])
    _ = await plugin.send(project)
    let context = try JSONSerialization.data(withJSONObject: ["type": "context", "model": "flux3.ckpt", "family": "flux3_5b", "tempFolder": folder.path])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil, Comment(rawValue: "\(status)"))
    let refused = try await call(plugin, "make_panorama")
    #expect(refused["isError"] as? Bool == true && refused["startsRun"] == nil)
    let size = try await call(plugin, "set_size", ["width": 1024])
    #expect(size["isError"] == nil, Comment(rawValue: "\(size)"))
    let badSize = try await call(plugin, "set_size", ["width": 1000])
    #expect(badSize["isError"] as? Bool == true)
  }

  nonisolated static let loraAdvisorBundlePath = ProcessInfo.processInfo.environment["DTHUB_LA_BUNDLE"]

  /// `DTHUB_LA_BUNDLE=/path/LoRAAdvisor.dthubplugin swift test --filter RealPluginToolsTests` (from `Plugins/LoRAAdvisor/Scripts/build.sh`).
  /// Only the manifest and refusals that change nothing: the plug-in keeps its notes in the user's own data folder.
  @Test(.enabled(if: RealPluginToolsTests.loraAdvisorBundlePath != nil))
  func theRealLoRAAdvisorBundleDeclaresItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.loraAdvisorBundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.loraadvisor")
    let tools = try #require(plugin.manifest.tools)
    #expect(
      tools.map(\.name) == [
        "list_loras", "get_lora", "set_notes", "set_weight_limits", "set_category", "set_turbo_settings", "set_trigger",
      ])
    #expect(tools.map(\.level.rawValue) == ["read", "read", "edit", "edit", "edit", "edit", "edit"])
    #expect(tools.first { $0.name == "list_loras" }?.parameters.contains { $0.name == "category" } == true)

    // Not active and without a context: every tool refuses, and nothing is written.
    for (tool, arguments) in [
      ("set_category", ["file": "x.ckpt", "category": "style"]), ("set_turbo_settings", ["file": "x.ckpt", "steps": 4]),
      ("set_trigger", ["file": "x.ckpt", "trigger": "x"]),
    ] as [(String, [String: Any])] {
      let refused = try await call(plugin, tool, arguments)
      #expect(refused["isError"] as? Bool == true, Comment(rawValue: "\(tool): \(refused)"))
    }
  }

  nonisolated static let promptMasterI4BundlePath = ProcessInfo.processInfo.environment["DTHUB_PMI4_BUNDLE"]

  /// `DTHUB_PMI4_BUNDLE=/path/PromptMasterI4.dthubplugin swift test --filter RealPluginToolsTests` (from
  /// `Plugins/PromptMasterI4/Scripts/build.sh`). As for Ming: the prompt is given in the context and no project is opened.
  @Test(.enabled(if: RealPluginToolsTests.promptMasterI4BundlePath != nil))
  func theRealPromptMasterI4BundleImportsTheGenerationPrompt() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.promptMasterI4BundlePath))
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: RecordingHost())
    #expect(plugin.manifest.id == "com.exiztenz.dthub.promptmasteri4")
    #expect(plugin.manifest.tools?.map(\.name).contains("import_json") == true)
    let json = ##"{"high_level_description": "A harbour.", "compositional_deconstruction": {"background": "fog", "elements": [{"type": "text", "bbox": [0, 0, 500, 500], "text": "HELLO", "desc": "white letters"}]}}"##
    _ = await plugin.send(try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "ideogram.ckpt", "family": "ideogram_4", "tempFolder": NSTemporaryDirectory(), "prompt": json,
    ]))
    _ = await plugin.send(PluginMessageType.bare("activate"))
    let imported = try await call(plugin, "import_json")
    #expect(imported["isError"] == nil, Comment(rawValue: "\(imported)"))
    #expect((imported["text"] as? String)?.contains("HELLO") == true)
    let refused = try await call(plugin, "import_json", ["json": "plain text"])
    #expect(refused["isError"] as? Bool == true)
  }

  nonisolated static let promptMasterMingBundlePath = ProcessInfo.processInfo.environment["DTHUB_PMMING_BUNDLE"]

  /// `DTHUB_PMMING_BUNDLE=/path/PromptMasterMing.dthubplugin swift test --filter RealPluginToolsTests` (from
  /// `Plugins/PromptMasterMing/Scripts/build.sh`). The prompt of the Generation is a test JSON given in the context; no project is
  /// opened, so the tab's state goes to the test process's own defaults.
  @Test(.enabled(if: RealPluginToolsTests.promptMasterMingBundlePath != nil))
  func theRealPromptMasterMingBundleImportsTheGenerationPrompt() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.promptMasterMingBundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.promptmasterming")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == [
      "get_status", "search_terms", "set_brief", "add_layer", "set_layer", "move_layer", "remove_layer", "import_json",
      "write_with_llm", "compose_with_llm", "send_to_generation",
    ])
    #expect(tools.allSatisfy { $0.level.rawValue != "generate" })
    #expect(plugin.manifest.families?.contains("ming_image") == true)

    let json = ##"{"canvas_settings": {"aspect_ratio": "1:1", "ambient_lighting": "soft light", "image_style": "flat poster"}, "layers": [{"description": "A blue background.", "coordinates": "cx: 0.500, cy: 0.500, w: 1.000, h: 1.000", "hierarchy_and_relation": "", "color_specs": ["#0000FF"]}, {"description": "A text element reading exactly \"HELLO\" in white letters.", "coordinates": "cx: 0.500, cy: 0.200, w: 0.600, h: 0.150", "hierarchy_and_relation": "At the top.", "color_specs": []}]}"##
    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "ming.ckpt", "family": "ming_image", "tempFolder": NSTemporaryDirectory(),
      "parameters": ["width": 1024, "height": 1024], "prompt": json,
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil, Comment(rawValue: "\(status)"))
    #expect((status["text"] as? String)?.contains("\"generationPromptIsMingJSON\" : true") == true)
    let imported = try await call(plugin, "import_json")
    #expect(imported["isError"] == nil, Comment(rawValue: "\(imported)"))
    let text = imported["text"] as? String ?? ""
    #expect(text.contains("HELLO") && text.contains("\"kind\" : \"text\""))
    let sent = try await call(plugin, "send_to_generation")
    #expect(sent["isError"] == nil && sent["startsRun"] == nil, Comment(rawValue: "\(sent)"))
    #expect(!host.received.isEmpty)
    let refused = try await call(plugin, "import_json", ["json": "not a layout"])
    #expect(refused["isError"] as? Bool == true)
  }

  nonisolated static let seamlessPatternBundlePath = ProcessInfo.processInfo.environment["DTHUB_SP_BUNDLE"]

  /// `DTHUB_SP_BUNDLE=/path/SeamlessPattern.dthubplugin swift test --filter RealPluginToolsTests` (from
  /// `Plugins/SeamlessPattern/Scripts/build.sh`). No project is opened, so nothing of the user's is read or written; the picture
  /// it checks is a test file in the temporary folder.
  @Test(.enabled(if: RealPluginToolsTests.seamlessPatternBundlePath != nil))
  func theRealSeamlessPatternBundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.seamlessPatternBundlePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.seamlesspattern")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "set_mode", "prepare_run", "stop", "check_seam"])
    #expect(tools.map(\.level.rawValue) == ["read", "edit", "edit", "edit", "read"])
    #expect(tools.allSatisfy { $0.level.rawValue != "generate" })
    #expect(plugin.manifest.families == ["krea_2", "z_image", "flux2_9b", "flux2_4b", "flux3_5b"])

    // The app's context says the server is not the custom one: the pipeline is refused and nothing is sent.
    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "flux_2_klein_base_9b_i8x.ckpt", "family": "flux2_9b", "customServer": false,
      "tempFolder": NSTemporaryDirectory(),
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))

    let status = try await call(plugin, "get_status")
    #expect(status["type"] as? String == "tool.result" && status["isError"] == nil, Comment(rawValue: "\(status)"))
    #expect((status["text"] as? String)?.contains("\"customServer\" : false") == true)
    let refused = try await call(plugin, "prepare_run")
    #expect(refused["isError"] as? Bool == true && refused["startsRun"] == nil)
    #expect((refused["text"] as? String)?.contains("DT Hub's own server") == true)
    #expect(host.received.isEmpty)
    let badMode = try await call(plugin, "set_mode", ["mode": "diagonal"])
    #expect(badMode["isError"] as? Bool == true)
    let missing = try await call(plugin, "check_seam", ["result_id": NSTemporaryDirectory() + "no-such-picture-\(UUID().uuidString).png"])
    #expect(missing["isError"] as? Bool == true)

    let picture = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sp-real-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: picture) }
    let space = CGColorSpaceCreateDeviceRGB()
    let context2D = try #require(
      CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context2D.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
    context2D.fill(CGRect(x: 0, y: 0, width: 128, height: 128))
    let image = try #require(context2D.makeImage())
    let destination = try #require(CGImageDestinationCreateWithURL(picture as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    let checked = try await call(plugin, "check_seam", ["result_id": picture.path])
    #expect(checked["isError"] == nil, Comment(rawValue: "\(checked)"))
    #expect((checked["text"] as? String)?.contains("leftRight") == true)
  }

  nonisolated static let depthPosePath = ProcessInfo.processInfo.environment["DTHUB_DP_BUNDLE"]

  /// `DTHUB_DP_BUNDLE=/path/DepthPose.dthubplugin swift test --filter RealPluginToolsTests`. Nothing of the user's is
  /// touched: the tools asked here neither open a picture nor change the tab.
  @Test(.enabled(if: RealPluginToolsTests.depthPosePath != nil))
  func theRealDepthPoseBundleOffersNormals() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.depthPosePath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.depthpose")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "make_maps", "send_to_moodboard"])
    let parameters = try #require(tools.first { $0.name == "make_maps" }).parameters.map(\.name)
    #expect(parameters == ["image", "depth", "pose", "normal", "depth_model", "send_to_moodboard"])

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dp-real-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "flux.ckpt", "family": "flux2_9b", "tempFolder": folder.path,
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))
    let status = try await call(plugin, "get_status")
    #expect((status["text"] as? String)?.contains("\"normalModel\"") == true, Comment(rawValue: "\(status)"))
    let refused = try await call(plugin, "make_maps", ["depth_model": "midas"])
    #expect(refused["isError"] as? Bool == true)
  }

  nonisolated static let refocusPath = ProcessInfo.processInfo.environment["DTHUB_RF_BUNDLE"]

  /// `DTHUB_RF_BUNDLE=/path/Refocus.dthubplugin swift test --filter RealPluginToolsTests`. Nothing of the user's is
  /// touched: the tools asked here read the card or are refused before they change it, and no picture is opened.
  @Test(.enabled(if: RealPluginToolsTests.refocusPath != nil))
  func theRealRefocusBundleAnswersItsTools() async throws {
    let bundle = URL(fileURLWithPath: try #require(Self.refocusPath))
    let host = RecordingHost()
    let plugin = try BundlePluginLoader().load(bundle, info: try PluginBundleReader.read(bundle), host: host)
    #expect(plugin.manifest.id == "com.exiztenz.dthub.refocus")
    let tools = try #require(plugin.manifest.tools)
    #expect(tools.map(\.name) == ["get_status", "set_source", "set_depth_model", "set_focus", "set_depth_curve", "set_blur_curve", "set_lens", "render", "save"])
    #expect(tools.map(\.level.rawValue) == ["read", "edit", "edit", "edit", "edit", "edit", "edit", "edit", "edit"])

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rf-real-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    // Before it is active the plug-in answers nothing about the card.
    #expect(try await call(plugin, "get_status")["isError"] as? Bool == true)
    let context = try JSONSerialization.data(withJSONObject: [
      "type": "context", "model": "flux.ckpt", "family": "flux2_9b", "tempFolder": folder.path,
    ])
    _ = await plugin.send(context)
    _ = await plugin.send(PluginMessageType.bare("activate"))
    let status = try await call(plugin, "get_status")
    #expect(status["isError"] as? Bool != true, Comment(rawValue: "\(status)"))
    #expect((status["text"] as? String)?.contains("\"hasPicture\":false") == true, Comment(rawValue: "\(status)"))
    #expect(try await call(plugin, "set_focus", ["x": 0.5, "y": 0.5])["isError"] as? Bool == true, "no picture yet")
    #expect(try await call(plugin, "set_focus", ["x": 4, "y": 0.5])["isError"] as? Bool == true)
    #expect(try await call(plugin, "set_blur_curve", ["points": "0:200"])["isError"] as? Bool == true)
    #expect(try await call(plugin, "set_lens", ["blades": 4])["isError"] as? Bool == true)
    #expect(try await call(plugin, "render")["isError"] as? Bool == true)
    #expect(try await call(plugin, "save")["isError"] as? Bool == true)
    #expect(try await call(plugin, "set_source", ["image": folder.appendingPathComponent("none.png").path])["isError"] as? Bool == true)
  }
}
