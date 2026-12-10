import CoreGraphics
import Foundation

extension PSState {
  // MARK: Reading

  /// What the view shows, as a source for the renderer.
  func viewSource() -> PSViewSource {
    effectiveSource == .result ? .panorama(resultImage!) : .layers(layers())
  }

  private var lastResultURL: URL? { lastResultPath.map { URL(fileURLWithPath: $0) } }

  /// Why the two «put back» buttons are off; nil when they are on.
  var putBackReason: PSCutout.PutBackReason? {
    PSCutout.putBackReason(
      memory: doc.lastCutout, lastResult: lastResultURL, imageSize: { [self] in patchSize($0) })
  }

  /// The same for the montage, which also needs the panorama the cutout was taken from.
  var putBackInPanoramaReason: PSCutout.PutBackReason? {
    if let reason = putBackReason { return reason }
    guard let path = doc.lastCutout?.resultPathAtExtraction else { return .noPanorama }
    return FileManager.default.fileExists(atPath: path) ? nil : .panoramaMissing
  }

  // MARK: Extracting

  /// Draws the view as it is now at the cutout size, remembers where it was taken and keeps the picture for the actions.
  @discardableResult
  func extractCutout() throws -> CGImage {
    // The panorama the view is taken from: the result (read again at its own size when the file is wider than the picture the tab shows, which is
    // reduced to 4096 px) or the canvas the stickers are placed on, as wide as the size chosen.
    var source = viewSource()
    var panoramaWidth = doc.size.width
    if effectiveSource == .result, let shown = resultImage {
      panoramaWidth = shown.width
      if let path = lastResultPath, let real = PSCutout.pixelSize(of: URL(fileURLWithPath: path)), real.width > shown.width,
        let full = PSResultLoader.load(URL(fileURLWithPath: path), maxSide: nil)
      {
        source = .panorama(full)
        panoramaWidth = full.width
      }
    }
    // The camera of the view, with the field of view widened so that the sides are multiples of 64 at the real resolution of the panorama.
    var camera = self.camera
    let frame = PSCutout.cutoutFrame(panoramaWidth: panoramaWidth, fov: camera.fov)
    camera.fov = frame.fov
    let image = try PSRendererFactory.make().renderView(source, camera: camera, width: frame.width, height: frame.height)
    cutoutImage = image
    mutate {
      $0.lastCutout = PSCutoutMemory(
        yaw: camera.yaw, pitch: camera.pitch, fov: camera.fov, width: frame.width, height: frame.height,
        resultPathAtExtraction: lastResultPath, patchPath: nil)
    }
    return image
  }

  // MARK: The actions

  var exchangeFolder: URL {
    URL(fileURLWithPath: tempFolder.isEmpty ? NSTemporaryDirectory() : tempFolder, isDirectory: true)
  }

  func writeTemporary(_ image: CGImage, prefix: String) throws -> URL {
    try? FileManager.default.createDirectory(at: exchangeFolder, withIntermediateDirectories: true)
    let url = exchangeFolder.appendingPathComponent("\(prefix)-\(UUID().uuidString).png")
    guard PSSender.writePNG(image, to: url) else { throw PSCutoutError.cannotWrite }
    return url
  }

  /// The answer of the app as the text to show: nil when it took the message.
  func problem(in answer: [String: Any]?) -> String? {
    guard let answer else { return text(.noAnswerFromApp) }
    if answer["type"] as? String == "error" { return answer["text"] as? String ?? text(.noAnswerFromApp) }
    if let problems = answer["problems"] as? [String], !problems.isEmpty { return problems.joined(separator: "\n") }
    return nil
  }

  func sendCutoutAsStartImage(contribute: PSContribute) async {
    let size = cutoutImage.map { (width: $0.width, height: $0.height) }
    await sendCutout(contribute: contribute) { PSCutoutActions.startImageBody(file: $0, width: size?.width ?? 0, height: size?.height ?? 0) }
  }

  func addCutoutToMoodboard(contribute: PSContribute) async { await sendCutout(contribute: contribute, body: PSCutoutActions.moodboardBody) }

  private func sendCutout(contribute: PSContribute, body: (URL) -> [String: Any]) async {
    error = nil
    guard let image = cutoutImage else {
      error = text(.cutoutNothing)
      return
    }
    do {
      let file = try writeTemporary(image, prefix: "panorama-360-cutout")
      error = problem(in: await contribute(body(file)))
    } catch {
      self.error = text(.sendFailed)
    }
  }

  func saveCutout(to url: URL) throws {
    guard let image = cutoutImage else { throw PSCutoutError.nothingExtracted }
    guard PSSender.writePNG(image, to: url) else { throw PSCutoutError.cannotWrite }
  }

  /// The retouched picture becomes a sticker where the cutout was taken, the canvas is shown and the sticker selected.
  func putBackAsSticker() {
    error = nil
    guard putBackReason == nil, let memory = doc.lastCutout, let patch = PSCutout.patch(memory: memory, lastResult: lastResultURL) else {
      error = text(.putBackOff)
      return
    }
    guard let folder = projectFolder else {
      error = text(.openProjectFirst)
      return
    }
    do {
      let picture = try addPicture(patch, folder)
      let sticker = Sticker(name: patch.lastPathComponent, file: picture.file, yaw: memory.yaw, pitch: memory.pitch, rot: 0, hfov: memory.fov)
      mutate {
        $0.stickers.append(sticker)
        $0.selectedID = sticker.id
        $0.viewMode = .plane
        $0.source = .canvas
        $0.lastCutout?.patchPath = patch.path
      }
    } catch {
      self.error = text(.unreadableFile, patch.lastPathComponent)
    }
  }

  /// The retouched picture is pasted on the panorama the cutout was taken from, with a soft edge, and the montage goes to the Results.
  func putBackInPanorama(contribute: PSContribute) async {
    error = nil
    guard putBackInPanoramaReason == nil, let memory = doc.lastCutout, let patchURL = PSCutout.patch(memory: memory, lastResult: lastResultURL),
      let backgroundPath = memory.resultPathAtExtraction, let background = PSResultLoader.load(URL(fileURLWithPath: backgroundPath), maxSide: nil),
      let patch = PSResultLoader.load(patchURL)
    else {
      error = text(.putBackOff)
      return
    }
    isSending = true
    defer { isSending = false }
    let folder = projectFolder
    do {
      let place = Sticker(name: "patch", file: "", yaw: memory.yaw, pitch: memory.pitch, rot: 0, hfov: memory.fov)
      // The retouch is brought to the pixel density it has in the panorama with a quality resize, so that it is pasted without the stair-steps of a
      // bilinear read squeezed by a factor of two or more.
      let density = PSCutout.patchDensityWidth(panoramaWidth: background.width, fov: memory.fov)
      var pasted = patch
      if patch.width > density {
        let height = max(1, Int((Double(patch.height) * Double(density) / Double(patch.width)).rounded()))
        pasted = PSPixels.scaled(patch, width: density, height: height) ?? patch
      }
      var layer = PSLayer(
        image: pasted, basis: PSProjection.basis(for: place, aspect: Double(patch.width) / Double(patch.height)), opacity: 1)
      layer.feather = 0.03
      let montage = try PSRendererFactory.make().render([layer], width: background.width, height: background.height, uOffset: 0, background: background)
      let file = try writeTemporary(montage, prefix: "panorama-360-montage")
      let description = text(.montageDescription, memory.yaw, memory.pitch, memory.fov)
      if let message = problem(in: await contribute(PSCutoutActions.montageBody(file: file, description: description))) {
        error = message
      } else if projectFolder == folder {
        // Only in the project the montage was made in: the app answered while the user may have opened another one.
        mutate { $0.lastCutout?.patchPath = patchURL.path }
      }
    } catch {
      self.error = text(.sendFailed)
    }
  }
}
