import CoreGraphics
import Foundation
import ImageIO

/// What «Send to Generation» tells the app: one `contribute` with a pipeline of one step that names the saved preset (its steps, guidance, sampler,
/// LoRA with its trigger phrase, model and refiner come from it), gives the ERP as the start image and asks the server to tile it left-right
/// (`seamless`), so the seam is closed by construction. The prompt is only the description of the place. The Run button then says «· Seamless».
/// Only DT Hub's own server tiles: with any other one `plainBody` puts the same things in the Generation tab, for a plain RUN, and the
/// seam is closed afterwards with «Fix the seam».
enum PSSender {
  static let width = 2048
  static let height = 1024
  static let startImageName = "panorama-360.png"

  /// The name on the Run button (the word «Seamless» is the point: no hidden seamless RUN).
  static let pipelineName = "Panorama 360 · Seamless"

  static func pipelineBody(startImage: URL, description: String, mode: PanoMode, size: PSSize = PSSizes.standard) -> [String: Any] {
    // The prompt is always sent, empty too: the preset has none, and the app would keep whatever the Generation tab held before.
    let step: [String: Any] = [
      "title": "Panorama",
      "preset": mode == .fast ? PSPresets.fastName : PSPresets.normalName,
      "startImage": ["path": startImage.path, "name": startImageName],
      "size": ["width": size.width, "height": size.height],
      "strength": 1.0,
      "fields": ["prompt": description.trimmingCharacters(in: .whitespacesAndNewlines)],
      "seamless": "leftRight",
    ]
    // The app runs a plug-in's pass with the tab's model and strength: it reads neither from the step. So, as the official plug-in
    // does, the preset (model, LoRA, trigger), the start image and a strength of 1 also go at the top, where the app puts them in the tab.
    let presetName = mode == .fast ? PSPresets.fastName : PSPresets.normalName
    return [
      "preset": presetName,
      "startImage": ["path": startImage.path, "name": startImageName],
      "strength": 1.0,
      "fields": ["width": size.width, "height": size.height],
      "pipeline": ["name": pipelineName, "steps": [step]],
    ]
  }

  /// The send without the tiling: no pipeline (one this plug-in had proposed is taken back), the app's plain RUN makes the panorama.
  static func plainBody(startImage: URL, description: String, mode: PanoMode, size: PSSize = PSSizes.standard) -> [String: Any] {
    [
      "preset": mode == .fast ? PSPresets.fastName : PSPresets.normalName,
      "startImage": ["path": startImage.path, "name": startImageName],
      "strength": 1.0,
      "fields": ["width": size.width, "height": size.height, "prompt": description.trimmingCharacters(in: .whitespacesAndNewlines)],
      "pipeline": NSNull(),
    ]
  }

  static func writePNG(_ image: CGImage, to url: URL) -> Bool {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
  }
}

extension PSState {
  /// The text of the box under the prompt for a model that is not a Base one: shown only once something has been sent (the preset changes the model).
  var warning: String? { hasSent && modelIsBase == false ? text(.notBaseWarning) : nil }

  /// Draws the ERP, writes it in the folder the app gave, and sends one `contribute`. What the app answers in `problems`, or an error, goes in `error`.
  func send(contribute: PSContribute) async {
    error = nil
    hasSent = false
    notice = nil
    let seamless = customServer == true
    guard projectFolder != nil else {
      error = text(.openProjectFirst)
      return
    }
    guard doc.stickers.contains(where: \.visible) else {
      error = text(.noVisibleSticker)
      return
    }
    isSending = true
    defer { isSending = false }
    let folder = URL(fileURLWithPath: tempFolder.isEmpty ? NSTemporaryDirectory() : tempFolder, isDirectory: true)
    // Always the same file: a second «Send» replaces the canvas the pipeline reads, and a repeated RUN finds it where it was.
    let file = folder.appendingPathComponent(PSSender.startImageName)
    do {
      let image = try renderedERP(width: doc.size.width, height: doc.size.height)
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      guard PSSender.writePNG(image, to: file) else {
        error = text(.sendFailed)
        return
      }
    } catch {
      self.error = text(.sendFailed)
      return
    }
    let body = seamless ? PSSender.pipelineBody : PSSender.plainBody
    guard let answer = await contribute(body(file, doc.description, doc.mode, doc.size)) else {
      error = text(.noAnswerFromApp)
      return
    }
    if answer["type"] as? String == "error" {
      error = answer["text"] as? String ?? text(.noAnswerFromApp)
    } else if let problems = answer["problems"] as? [String], !problems.isEmpty {
      error = problems.joined(separator: "\n")
    } else {
      hasSent = true
      if !seamless { notice = text(.sentPlain) }
    }
  }
}
