import CoreGraphics
import Foundation
import HubKit
import ImageIO
import UniformTypeIdentifiers

/// Where generated images are written (spec §7: saved automatically, as PNG with the prompt
/// and the configuration inside).
public protocol ImageStore: Sendable {
  /// Saves one image of a RUN and returns its file. `elapsed` is the time it took to make, in seconds
  /// (nil when unknown); it goes into the file's metadata.
  func save(_ image: CGImage, job: GenerationJob, index: Int, date: Date, elapsed: TimeInterval?) throws -> URL
  /// Whether a clip is kept as a folder of frames instead of an MP4, as chosen at the moment of saving.
  var savesVideoAsFrames: Bool { get }
  /// Moves a saved file to the Trash (a file that is not there any more counts as done).
  func trash(_ url: URL) throws
}

extension ImageStore {
  public var savesVideoAsFrames: Bool { false }

  /// Saves an image whose time is not known.
  public func save(_ image: CGImage, job: GenerationJob, index: Int, date: Date) throws -> URL {
    try save(image, job: job, index: index, date: date, elapsed: nil)
  }

  public func trash(_ url: URL) throws {
    try Self.trashOne(url)
    // A video's poster takes its MP4 along (a twin that is not there is no error).
    if url.pathExtension.lowercased() == "png" {
      try Self.trashOne(Self.videoURL(forPoster: url))
      if Self.hasFrames(forPoster: url) { try Self.trashOne(Self.framesURL(forPoster: url)) }
      // The float twin goes too, only when DT Hub wrote it.
      if FloatTIFF.exists(besides: url) { try Self.trashOne(FloatTIFF.url(besides: url)) }
    }
  }

  private static func trashOne(_ url: URL) throws {
    do {
      try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
      return
    } catch {
      throw ImageStoreError.cannotTrash(error.localizedDescription)
    }
  }

  /// The MP4 that sits next to a video's poster: same name, extension `mp4`.
  public static func videoURL(forPoster poster: URL) -> URL {
    poster.deletingPathExtension().appendingPathExtension("mp4")
  }

  /// The folder of frames that sits next to a video's poster: same name, with `-frames`.
  public static func framesURL(forPoster poster: URL) -> URL {
    let base = poster.deletingPathExtension().lastPathComponent
    return poster.deletingLastPathComponent().appendingPathComponent("\(base)-frames", isDirectory: true)
  }

  /// Whether DT Hub wrote the frames of this poster: its folder holds the first one, by name.
  public static func hasFrames(forPoster poster: URL) -> Bool {
    FileManager.default.fileExists(atPath: frameURL(forPoster: poster, number: 1).path)
  }

  private static func frameURL(forPoster poster: URL, number: Int) -> URL {
    let base = poster.deletingPathExtension().lastPathComponent
    return framesURL(forPoster: poster).appendingPathComponent("\(base)-\(String(format: "%04d", number)).png")
  }

  private static func writeFrames(_ video: GeneratedVideo, forPoster poster: URL, cropTo target: (width: Int, height: Int)?) throws {
    guard let first = video.frames.first else { throw MP4EncoderError.noFrames }
    let crop = MP4Encoder.centeredCrop(frameWidth: first.width, frameHeight: first.height, target: target)
    try FileManager.default.createDirectory(at: framesURL(forPoster: poster), withIntermediateDirectories: false)
    for (index, frame) in video.frames.enumerated() {
      let url = frameURL(forPoster: poster, number: index + 1)
      guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
      else { throw ImageStoreError.cannotWrite(url.path) }
      CGImageDestinationAddImage(destination, MP4Encoder.cropped(frame, to: crop), nil)
      guard CGImageDestinationFinalize(destination) else { throw ImageStoreError.cannotWrite(url.path) }
    }
  }

  /// Saves a clip: its first frame as the poster PNG (which carries the job) and, next to it, the MP4 or the folder
  /// of frames (`savesVideoAsFrames`; the sound is not kept then). Returns the poster. If the clip cannot be written
  /// the poster is removed again.
  public func saveVideo(_ video: GeneratedVideo, job: GenerationJob, date: Date, elapsed: TimeInterval?) async throws -> URL {
    guard let first = video.frames.first else { throw ImageStoreError.cannotWrite(MP4EncoderError.noFrames.localizedDescription) }
    let poster = try save(first, job: job, index: 0, date: date, elapsed: elapsed)
    let asFrames = savesVideoAsFrames
    do {
      if asFrames {
        try Self.writeFrames(video, forPoster: poster, cropTo: job.parameters.activeVideoOutput)
      } else {
        try await MP4Encoder.write(video, to: Self.videoURL(forPoster: poster), cropTo: job.parameters.activeVideoOutput)
      }
    } catch {
      try? FileManager.default.removeItem(at: poster)
      try? FileManager.default.removeItem(at: asFrames ? Self.framesURL(forPoster: poster) : Self.videoURL(forPoster: poster))
      throw ImageStoreError.cannotWrite("\(error)")
    }
    return poster
  }
}

public enum ImageStoreError: Error, Equatable, Sendable {
  case cannotWrite(String)
  case cannotTrash(String)
}

/// PNG files in `folder/yyyy-MM-dd/HHmmss-<seed>[-<n>].png`. The PNG "Description" holds the
/// prompt; the EXIF "UserComment" holds the job as JSON, written by `metadata`: in the app, the layout of Draw Things
/// with DT Hub's own job under `dthub` (`DrawThingsMetadata`); before, and by default, the job itself with one more key,
/// `elapsedSeconds`. `job(in:)` and `elapsed(in:)` read both. ImageIO does not write the PNG "Comment" chunk, hence EXIF.
public struct PNGImageStore: ImageStore {
  public let folder: URL
  public let savesVideoAsFrames: Bool
  /// The key of the time in the job's JSON; the job's own decoding ignores it.
  static let elapsedKey = GenerationJob.elapsedKey

  /// Writes the "UserComment" of a picture from its job and the seconds it took.
  public let metadata: @Sendable (GenerationJob, TimeInterval?) -> String
  /// The PNG "Description": the prompt alone, or in the app the layout of Draw Things (prompt, negative, parameters).
  public let description: @Sendable (GenerationJob) -> String

  public init(
    folder: URL,
    metadata: @escaping @Sendable (GenerationJob, TimeInterval?) -> String = PNGImageStore.legacyComment,
    description: @escaping @Sendable (GenerationJob) -> String = { $0.promptWithTriggers },
    savesVideoAsFrames: Bool = false
  ) {
    self.savesVideoAsFrames = savesVideoAsFrames
    self.description = description
    self.folder = folder
    self.metadata = metadata
  }

  public func save(_ image: CGImage, job: GenerationJob, index: Int, date: Date, elapsed: TimeInterval?) throws -> URL {
    let day = Self.format(date, "yyyy-MM-dd")
    let directory = folder.appendingPathComponent(day, isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      throw ImageStoreError.cannotWrite(error.localizedDescription)
    }
    let base = "\(Self.format(date, "HHmmss"))-\(job.parameters.seed)" + (index > 0 ? "-\(index + 1)" : "")
    let url = Self.unusedURL(in: directory, base: base)

    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw ImageStoreError.cannotWrite(url.path) }
    let json = metadata(job, elapsed)
    let properties: [CFString: Any] = [
      kCGImagePropertyPNGDictionary: [
        kCGImagePropertyPNGDescription: description(job),
        kCGImagePropertyPNGSoftware: "DT Hub",
      ],
      kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: json],
    ]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw ImageStoreError.cannotWrite(url.path) }
    return url
  }

  /// A saved picture decoded with its longest side at most `maxPixel` (the strip of the Results
  /// window keeps small ones; the chosen image is loaded larger).
  public static func image(at url: URL, maxPixel: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: max(maxPixel, 1),
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  /// The job saved inside a PNG written by this store, or nil.
  public static func job(in url: URL) -> GenerationJob? {
    if let object = ownObject(in: url), let data = try? JSONSerialization.data(withJSONObject: object),
      let job = try? JSONDecoder().decode(GenerationJob.self, from: data)
    {
      return job
    }
    return drawThingsJob(in: url) ?? description(in: url).flatMap(DrawThingsDescription.job)
  }

  /// The job of a picture Draw Things wrote itself (no `dthub` part): read from the keys of its "UserComment" (`c`,
  /// `uc`, `seed`, `steps`, `sampler`, `scale`, `shift`, `size`, `model`, `strength`, `lora`, `v2`).
  /// Nil when the comment is not in that layout.
  static func drawThingsJob(in url: URL) -> GenerationJob? {
    guard let json = comment(in: url),
      let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
      let prompt = object["c"] as? String
    else { return nil }
    let v2 = object["v2"] as? [String: Any] ?? [:]
    func number(_ key: String) -> Double? {
      ((object[key] ?? v2[key]) as? NSNumber)?.doubleValue
    }
    var parameters = GenerationParameters()
    if let size = (object["size"] as? String)?.split(whereSeparator: { $0 == "x" || $0 == "×" }).compactMap({ Int($0) }),
      size.count == 2
    {
      (parameters.width, parameters.height) = (size[0], size[1])
    } else if let width = number("width"), let height = number("height") {
      (parameters.width, parameters.height) = (Int(width), Int(height))
    }
    if let steps = number("steps") { parameters.steps = Int(steps) }
    if let scale = number("scale") ?? number("guidanceScale") { parameters.guidanceScale = scale }
    if let shift = number("shift") { parameters.shift = shift }
    if let seed = number("seed") {
      parameters.seed = UInt32(truncatingIfNeeded: Int64(seed))
      parameters.randomSeed = false
    }
    if let name = object["sampler"] as? String, let sampler = Sampler.allCases.first(where: { $0.displayName == name }) {
      parameters.sampler = sampler
    } else if let raw = (v2["sampler"] as? NSNumber)?.intValue, let sampler = Sampler(rawValue: raw) {
      parameters.sampler = sampler
    }
    let loras = (object["lora"] as? [[String: Any]]) ?? (object["loras"] as? [[String: Any]])
      ?? (v2["loras"] as? [[String: Any]]) ?? []
    parameters.loras = loras.compactMap { entry in
      guard let file = entry["file"] as? String, !file.isEmpty else { return nil }
      return LoRASelection(file: file, weight: (entry["weight"] as? NSNumber)?.doubleValue ?? 1)
    }
    return GenerationJob(
      prompt: prompt, negativePrompt: object["uc"] as? String ?? "",
      model: object["model"] as? String ?? v2["model"] as? String ?? "",
      parameters: parameters, imageStrength: number("strength"))
  }

  /// The seconds the image took, saved inside a PNG written by this store; nil for a file from before
  /// the time was kept.
  public static func elapsed(in url: URL) -> TimeInterval? {
    ownObject(in: url)?[elapsedKey] as? Double
  }

  /// DT Hub's own part of the "UserComment": under `dthub` in the layout of Draw Things, the whole of it before.
  private static func ownObject(in url: URL) -> [String: Any]? {
    guard let json = comment(in: url),
      let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    else { return nil }
    return object[GenerationJob.metadataKey] as? [String: Any] ?? object
  }

  /// The layout before 0.2.3: the job as JSON, with the time when it is known.
  @Sendable public static func legacyComment(for job: GenerationJob, elapsed: TimeInterval?) -> String {
    let object = job.metadataObject(elapsed: elapsed)
    guard !object.isEmpty, let data = try? JSONSerialization.data(withJSONObject: object) else { return "" }
    return (String(data: data, encoding: .utf8) ?? "").jsonASCIIEscaped
  }

  /// The PNG "Description" of a picture (the prompt, or in the app the layout of Draw Things), as it is.
  public static func description(in url: URL) -> String? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]
    else { return nil }
    return png[kCGImagePropertyPNGDescription] as? String
  }

  /// The "UserComment" of a picture, as it is.
  public static func comment(in url: URL) -> String? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
    else { return nil }
    return exif[kCGImagePropertyExifUserComment] as? String
  }

  private static func unusedURL(in directory: URL, base: String) -> URL {
    var url = directory.appendingPathComponent("\(base).png")
    var counter = 2
    // A float TIFF left behind takes the name too: it must not pass for the new picture's twin.
    while FileManager.default.fileExists(atPath: url.path)
      || FileManager.default.fileExists(atPath: FloatTIFF.url(besides: url).path)
      || FileManager.default.fileExists(atPath: Self.framesURL(forPoster: url).path)
    {
      url = directory.appendingPathComponent("\(base)_\(counter).png")
      counter += 1
    }
    return url
  }

  private static func format(_ date: Date, _ pattern: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = pattern
    return formatter.string(from: date)
  }
}
