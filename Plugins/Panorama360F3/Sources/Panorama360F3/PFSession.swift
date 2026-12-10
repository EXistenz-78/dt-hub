import CoreGraphics
import Foundation
import ImageIO

/// Why nothing was made of a pipeline that ended.
enum PFProblem: Equatable {
  case stopped
  case failed
  case closed
  /// The run finished but the app did not send the picture it made.
  case noPicture
  /// The picture the Seamfix pass made is not the size of the pass.
  case wrongSize
  case unreadable
}

enum PFOutcome {
  /// A panorama for the Results: the seam corrected by the Seamfix pass (a `seamOnly` run).
  case panorama(CGImage, corrected: Bool)
  /// The panorama of the one seamless pass of a `generate` run: its seam is closed by construction, nothing was retouched.
  case native(CGImage)
  case nothing(PFProblem)
}

/// One run of the guided pipeline, as DT Hub drives it. `generate` has one pass (the panorama from the Moodboard pictures, tiled left-right by the
/// server, so its seam is closed by construction; with any other server the pass is not tiled and «Fix the seam» closes it); `seamOnly` has the Seamfix pass alone, on a panorama the plug-in already has (the fallback). `next` gives the pass asked for, `end` takes what
/// the model made and puts it back. The files it writes in `folder` are deleted by `end`.
final class PFSession: @unchecked Sendable {
  enum Kind {
    case generate(images: [URL], description: String, size: PFSize, seamless: Bool = true)
    case seamOnly(panorama: CGImage)
  }

  typealias Previous = (path: String, width: Int, height: Int)

  /// The tiling asked of the panorama pass: the left and right edges meet (the poles of an equirectangular picture do not wrap).
  static let seamless = "leftRight"

  private let kind: Kind
  private let folder: URL
  /// The panorama the square is made from and the result is put back into (the one of pass 1, or the given one).
  private var panorama: CGImage?
  private var plan: PFSeamPlan?
  private var given = 0
  private var finished = false
  private var files: [URL] = []

  init(kind: Kind, folder: URL) {
    self.kind = kind
    self.folder = folder
    if case .seamOnly(let image) = kind {
      panorama = image
      if case .success(let found) = PFSeam.plan(width: image.width, height: image.height) { plan = found }
    }
  }

  var passCount: Int {
    switch kind {
    case .generate: 1
    case .seamOnly: 1
    }
  }

  /// A pass like the real one, for the meter of computing units: the preset and the size.
  func estimate() -> [String: Any] {
    switch kind {
    case .generate(_, _, let size, let seamless):
      Self.tiled(["preset": PFPresets.panoName, "size": ["width": size.width, "height": size.height]], seamless)
    case .seamOnly(let image):
      ["preset": PFPresets.seamName, "size": ["width": plan?.side ?? image.height, "height": plan?.side ?? image.height]]
    }
  }

  /// The pass asked for, or `{"done":true}` when it is not the next one in order, cannot be made, or there is none.
  func next(index: Int, previous: Previous?) -> [String: Any] {
    let done: [String: Any] = ["done": true]
    guard !finished, index == given + 1 else { return done }
    switch kind {
    case .generate(let images, let description, let size, let seamless):
      guard index == 1, let pass = firstPass(images: images, description: description, size: size) else { return done }
      given = 1
      return Self.tiled(pass, seamless)
    case .seamOnly:
      guard index == 1, let panorama, let plan, let pass = seamPass(panorama: panorama, plan: plan) else { return done }
      given = 1
      return pass
    }
  }

  /// The run is over. A `generate` run with `finished` and the picture of its one pass (`previous`) gives the native panorama; a `seamOnly` run gives the
  /// corrected one when the Seamfix picture is usable; otherwise nothing, and why.
  func end(reason: String, previous: Previous?) -> PFOutcome {
    defer { for file in files { try? FileManager.default.removeItem(at: file) } }
    guard !finished else { return .nothing(.closed) }
    finished = true
    switch reason {
    case "finished": break
    case "stopped": return .nothing(.stopped)
    case "closed": return .nothing(.closed)
    default: return .nothing(.failed)
    }
    if case .generate(_, _, let size, let seamless) = kind {
      guard let previous else { return .nothing(.noPicture) }
      guard previous.width == size.width, previous.height == size.height else { return .nothing(.wrongSize) }
      guard let picture = Self.load(URL(fileURLWithPath: previous.path)) else { return .nothing(.unreadable) }
      guard picture.width == size.width, picture.height == size.height else { return .nothing(.wrongSize) }
      return seamless ? .native(picture) : .panorama(picture, corrected: false)
    }
    if let outcome = merged(previous: previous) { return outcome }
    return .nothing(failure(previous: previous))
  }

  // MARK: passes

  /// The pass with the left-right tiling asked of DT Hub's own server; as it is when the server cannot tile.
  private static func tiled(_ pass: [String: Any], _ seamless: Bool) -> [String: Any] {
    seamless ? pass.merging(["seamless": PFSession.seamless]) { _, new in new } : pass
  }

  private func firstPass(images: [URL], description: String, size: PFSize) -> [String: Any]? {
    guard !images.isEmpty else { return nil }
    var moodboard: [[String: Any]] = []
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      for (index, url) in images.enumerated() {
        let copy = folder.appendingPathComponent("reference-\(index + 1)-\(UUID().uuidString).\(url.pathExtension)")
        try FileManager.default.copyItem(at: url, to: copy)
        files.append(copy)
        moodboard.append(["path": copy.path, "name": url.lastPathComponent])
      }
    } catch {
      return nil
    }
    return [
      "title": "Panorama", "preset": PFPresets.panoName, "moodboard": moodboard, "size": ["width": size.width, "height": size.height],
      "fields": ["prompt": PFPrompt.panorama(imageCount: images.count, description: description), "highRes": true, "randomSeed": true] as [String: Any],
      "loras": [PFPresets.lora(seam: false)],
    ]
  }

  /// The Seamfix pass: the square with the white bar as the start image, no Moodboard, an empty prompt (DT Hub adds the trigger word).
  private func seamPass(panorama: CGImage, plan: PFSeamPlan) -> [String: Any]? {
    guard let square = PFSeam.square(from: panorama, plan: plan, withBar: true), let data = PFPixels.pngData(square) else { return nil }
    let url = folder.appendingPathComponent("seam-square-\(UUID().uuidString).png")
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try data.write(to: url)
    } catch {
      return nil
    }
    files.append(url)
    return [
      "title": "Giunzione", "preset": PFPresets.seamName, "startImage": ["path": url.path, "name": "seam-square"],
      "size": ["width": plan.side, "height": plan.side], "strength": 1.0,
      "fields": ["prompt": "", "highRes": true, "randomSeed": true] as [String: Any],
      "loras": [PFPresets.lora(seam: true)],
    ]
  }

  // MARK: end

  /// The corrected panorama when the picture of the Seamfix pass is there, the right size and readable.
  private func merged(previous: Previous?) -> PFOutcome? {
    // The pass is run at exactly its size; a square picture of another size is scaled to it (spec §6), anything else cannot be used.
    guard let previous, let panorama, let plan, previous.width == previous.height,
      let generated = Self.load(URL(fileURLWithPath: previous.path)), generated.width == generated.height,
      let square = Self.scaled(generated, toSide: plan.side), let image = PFSeam.merge(result: square, into: panorama, plan: plan)
    else { return nil }
    return .panorama(image, corrected: true)
  }

  /// Why a `finished` run could not be corrected (for `seamOnly`, which has no raw panorama to fall back on).
  private func failure(previous: Previous?) -> PFProblem {
    guard let previous else { return .noPicture }
    guard previous.width == previous.height else { return .wrongSize }
    return Self.load(URL(fileURLWithPath: previous.path)) == nil ? .unreadable : .failed
  }

  /// The picture at `side × side` (high-quality interpolation); the picture itself when it already is that size.
  static func scaled(_ image: CGImage, toSide side: Int) -> CGImage? {
    guard image.width != side || image.height != side else { return image }
    guard let context = CGContext(
      data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return context.makeImage()
  }

  static func load(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }
}
