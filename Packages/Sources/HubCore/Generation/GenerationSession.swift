import CoreGraphics
import Foundation
import HubKit
import ImageIO
import Observation
import OSLog
import UniformTypeIdentifiers

/// One image of the session strip (spec §7), with the job that made it.
public struct GeneratedImage: Identifiable, Sendable {
  public let id = UUID()
  public let image: CGImage
  public let job: GenerationJob
  public let date: Date
  /// nil when saving failed; `saveError` says why.
  public let fileURL: URL?
  public let saveError: String?
  /// Seconds the image took to make (the time of its generation call, shared by the images of one call);
  /// nil for a picture saved before the time was kept.
  public var elapsed: TimeInterval?
  /// True for a picture read back from its file at launch: `image` is a small version of it.
  public var isRestored = false
  /// True when a float TIFF was saved next to the PNG; found once, so that views do not read the disk.
  public var hasFloatTwin = false
  /// The MP4 next to the poster when the result is a video; nil for pictures (and for a video whose file is gone).
  public var videoURL: URL?
  /// The folder of frames next to the poster, for a clip saved that way instead of as an MP4.
  public var framesURL: URL?
  /// The clip length in seconds; nil for pictures.
  public var videoSeconds: Double?
  /// True for a clip cut short (Stop or an error): it holds the frames made so far.
  public var isPartialVideo = false
}

extension GeneratedImage {
  /// A picture read back from its file (the job is inside the PNG): the strip at launch and the Explore gallery use it.
  /// `image` is a version with its longest side at most `maxPixel`. Nil when the file has no readable job or picture.
  public static func fromFile(_ url: URL, date: Date, maxPixel: Int) -> GeneratedImage? {
    guard let job = PNGImageStore.job(in: url), let image = PNGImageStore.image(at: url, maxPixel: maxPixel)
    else { return nil }
    var restored = GeneratedImage(
      image: image, job: job, date: date, fileURL: url, saveError: nil, elapsed: PNGImageStore.elapsed(in: url),
      isRestored: true)
    restored.hasFloatTwin = FloatTIFF.exists(besides: url)
    if job.isVideo {
      let mp4 = PNGImageStore.videoURL(forPoster: url)
      if FileManager.default.fileExists(atPath: mp4.path) { restored.videoURL = mp4 }
      if PNGImageStore.hasFrames(forPoster: url) { restored.framesURL = PNGImageStore.framesURL(forPoster: url) }
      restored.videoSeconds = job.videoSeconds
    }
    return restored
  }
}

/// The picture a pass of a pipeline the plug-in guides made: written to a file of its own, kept out of the strip and
/// of the output folder (`GenerationSession.start(…intermediate:)`).
public struct IntermediateResult: Equatable, Sendable {
  public let url: URL
  public let width: Int
  public let height: Int

  public init(url: URL, width: Int, height: Int) {
    self.url = url
    self.width = width
    self.height = height
  }
}

/// Runs generations, one at a time: progress, live preview, results, Stop (spec §7, §10).
@MainActor
@Observable
public final class GenerationSession {
  public enum Phase: Equatable, Sendable {
    case idle
    /// `step` is nil while the server encodes the prompt or decodes the image.
    case running(step: Int?, totalSteps: Int)
    case failed(BackendError)
  }

  /// Which batch of the RUN is running (1-based).
  public struct Batch: Equatable, Sendable {
    public let index: Int
    public let count: Int
    public init(index: Int, count: Int) {
      self.index = index
      self.count = count
    }
  }

  public private(set) var phase: Phase = .idle
  public private(set) var batch = Batch(index: 1, count: 1)
  /// The latest preview while running; cleared when a RUN starts.
  public private(set) var preview: CGImage?
  /// Newest first.
  public private(set) var results: [GeneratedImage] = []
  /// True when the last RUN ended because Stop was pressed (the phase is `.idle` then, as after a normal end);
  /// false while a RUN is under way and after one that finished or failed.
  public private(set) var lastRunWasStopped = false
  /// The picture of the last RUN started with `intermediate`; nil before it arrives, and after any other RUN starts.
  public private(set) var intermediateResult: IntermediateResult?

  @ObservationIgnored private let store: any ImageStore
  @ObservationIgnored private var history: ResultsHistoryStore?
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var adoptions: [Task<Bool, Never>] = []

  /// Longest side of the pictures read back at launch.
  public nonisolated static let restoredThumbnailSize = 512
  /// The longest side a saved result is kept at in memory for the strip and the preview: the screen
  /// needs no more, and an 8192-pixel image (Tiled Diffusion) is 256 MiB. The file keeps the original.
  public nonisolated static let displayPixels = 2048

  /// With a `history`, the strip survives the app: it is saved after every RUN and read back by
  /// `restoreHistory`.
  public init(store: any ImageStore, history: ResultsHistoryStore? = nil) {
    self.store = store
    self.history = history
  }

  public var isRunning: Bool {
    if case .running = phase { return true }
    return false
  }

  /// Starts a RUN of one job; ignored while one is running.
  public func start(_ job: GenerationJob, backend: any GenerationBackend, monitor: ConnectionMonitor) {
    start([job], backend: backend, monitor: monitor)
  }

  /// Starts a RUN made of batches, run one after the other (see `batchesForRun`); ignored
  /// while one is running. The monitor's checks pause meanwhile. Every batch gets the same
  /// `inputs` (the Control tab's images).
  ///
  /// With `intermediate` the last image of the RUN is written to that file and goes neither to the strip nor to the output
  /// folder (`intermediateResult` says where it is): the passes of a pipeline a plug-in guides hand their pictures back
  /// to the plug-in, and only what the plug-in makes of them is a result.
  ///
  /// `finish` changes each picture of the RUN before it is saved (away from the main actor); the passes with
  /// `intermediate`, videos and float TIFFs stay as the server sends them.
  public func start(
    _ batches: [GenerationJob], inputs: GenerationInputs = .none, backend: any GenerationBackend,
    monitor: ConnectionMonitor, intermediate: URL? = nil, finish: (@Sendable (CGImage) -> CGImage)? = nil
  ) {
    guard !isRunning, let first = batches.first else { return }
    swapInUse = batches.first?.modelSwap
    phase = .running(step: nil, totalSteps: first.parameters.steps)
    lastRunWasStopped = false
    intermediateResult = nil
    batch = Batch(index: 1, count: batches.count)
    preview = nil
    monitor.pause()
    let store = store
    task = Task {
      defer { monitor.resume() }
      do {
        for (number, job) in batches.enumerated() {
          try Task.checkCancellation()
          batch = Batch(index: number + 1, count: batches.count)
          phase = .running(step: nil, totalSteps: job.parameters.steps)
          var began = ContinuousClock.now
          var floats: [FloatImageMaker?] = []
          for try await update in backend.generate(job, inputs: inputs) {
            switch update {
            case .progress(let step, let total):
              phase = .running(step: step, totalSteps: total)
            case .preview(let image):
              preview = image
            case .floatImages(let images):
              floats = images
            case .finished(let images) where intermediate != nil:
              if let intermediate, let image = images.last,
                await Self.writePNG(image, to: intermediate)
              {
                intermediateResult = IntermediateResult(url: intermediate, width: image.width, height: image.height)
              }
            case .finished(let images):
              let took = began.duration(to: .now)
              began = .now
              let seconds = Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18
              let saved = await Self.save(
                images, floats: floats, of: job, elapsed: seconds / Double(max(images.count, 1)), in: store, finish: finish)
              floats = []
              results.insert(contentsOf: saved, at: 0)
              // Saved before the strip is cut: what leaves the strip stays in the history file.
              persistHistory()
              trimStrip()
            case .finishedVideo(let video) where intermediate != nil:
              if let intermediate, let image = video.frames.first, await Self.writePNG(image, to: intermediate) {
                intermediateResult = IntermediateResult(url: intermediate, width: image.width, height: image.height)
              }
            case .finishedVideo(let video):
              let took = began.duration(to: .now)
              began = .now
              let seconds = Double(took.components.seconds) + Double(took.components.attoseconds) / 1e18
              if let saved = await Self.saveVideo(video, of: job, elapsed: seconds, in: store) {
                results.insert(saved, at: 0)
                persistHistory()
                trimStrip()
              }
            }
          }
        }
        // A stream cut short by Stop ends quietly: the cancellation is only visible on the task.
        lastRunWasStopped = Task.isCancelled
        phase = .idle
      } catch is CancellationError {
        lastRunWasStopped = true
        phase = .idle
      } catch {
        phase = .failed(error as? BackendError ?? .generationFailed(String(describing: error)))
      }
      task = nil
    }
  }

  /// Stop: cancels the RUN on the server; the batches already finished are kept, the one
  /// running is lost (Draw Things sends its images only at the end).
  public func cancel() {
    task?.cancel()
  }

  /// Waits for the current RUN to end (tests).
  public func waitUntilFinished() async {
    await task?.value
  }

  /// The other model files of the RUN started last: a failure may come from them.
  public private(set) var swapInUse: ModelSwap?

  /// Shows a failure for a RUN that could not start (its inputs could not be prepared).
  public func fail(with error: BackendError) {
    guard !isRunning else { return }
    swapInUse = nil
    phase = .failed(error)
  }

  /// Brings back the strip of the last launches, or fills it again after pictures left it: the saved results that
  /// are still on disk and still carry their job, small and away from the main actor, up to the strip's limit.
  /// What is already in the strip (a RUN that finished meanwhile) stays ahead and is not listed twice.
  public func restoreHistory() async {
    guard let history else { return }
    let needed = ResultsHistoryStore.displayLimit - results.count
    guard needed > 0 else { return }
    let entries = history.load()
    let present = Set(results.compactMap(\.fileURL))
    let restored = await Task.detached(priority: .utility) {
      Self.restoredImages(entries, skipping: present, upTo: needed)
    }.value
    // The project may have changed while the pictures were read: they belong to the old strip then.
    guard self.history?.fileURL == history.fileURL else { return }
    let now = Set(results.compactMap(\.fileURL))
    let room = ResultsHistoryStore.displayLimit - results.count
    results.append(contentsOf: restored.filter { $0.fileURL.map { !now.contains($0) } ?? false }.prefix(max(room, 0)))
  }

  /// Lists again the pictures of `folder` (a project's `yyyy-MM-dd` folders) that carry their job and that the history
  /// does not know, for example ones that left the file when it was shorter. Returns how many were added; the strip
  /// then fills up to its limit.
  @discardableResult
  public func rebuildHistory(from folder: URL) async -> Int {
    guard let history else { return 0 }
    let known = Set(history.load().map(\.path))
    let found = await Task.detached(priority: .utility) {
      ProjectImages.allImages(in: folder).filter {
        !known.contains($0.url.path) && PNGImageStore.job(in: $0.url) != nil
      }
    }.value
    guard self.history?.fileURL == history.fileURL, !found.isEmpty else { return 0 }
    let merged = history.load() + found.map { ResultsHistoryEntry(path: $0.url.path, date: $0.date) }
    history.save(merged.sorted { $0.date > $1.date })
    await restoreHistory()
    return found.count
  }

  /// Keeps the strip within its limit: the older pictures stay in the history file and come back when room is made.
  private func trimStrip() {
    let limit = ResultsHistoryStore.displayLimit
    if results.count > limit { results.removeLast(results.count - limit) }
  }

  /// The strip of another project: empties the strip, takes that project's list and reads its pictures back. Refused
  /// while a RUN is under way (the RUN would be listed in the wrong project).
  public func switchHistory(to history: ResultsHistoryStore?) async {
    guard !isRunning else { return }
    results = []
    self.history = history
    await restoreHistory()
  }

  private nonisolated static func restoredImages(
    _ entries: [ResultsHistoryEntry], skipping present: Set<URL>, upTo count: Int
  ) -> [GeneratedImage] {
    var images: [GeneratedImage] = []
    for entry in entries where !present.contains(URL(fileURLWithPath: entry.path)) {
      if let image = restoredImage(entry) { images.append(image) }
      if images.count >= count { break }
    }
    return images
  }

  private nonisolated static func restoredImage(_ entry: ResultsHistoryEntry) -> GeneratedImage? {
    GeneratedImage.fromFile(URL(fileURLWithPath: entry.path), date: entry.date, maxPixel: restoredThumbnailSize)
  }

  /// Writes the strip's files, newest first, keeping the older entries not read back yet (but not
  /// the `removed` ones).
  private func persistHistory(removing removed: Set<String> = []) {
    guard let history else { return }
    let current = results.compactMap { result in
      result.fileURL.map { ResultsHistoryEntry(path: $0.path, date: result.date) }
    }
    let listed = Set(current.map(\.path))
    history.save(current + history.load().filter { !listed.contains($0.path) && !removed.contains($0.path) })
  }

  /// Takes the images out of the strip and moves their files to the Trash. An image that was never
  /// saved only leaves the strip. A file the Trash refuses stays in the strip; the reasons come back,
  /// one per file. The history file forgets what went.
  @discardableResult
  public func remove(_ ids: Set<GeneratedImage.ID>) -> [String] {
    var failures: [String] = []
    var gone: Set<GeneratedImage.ID> = []
    var removedPaths: Set<String> = []
    for result in results where ids.contains(result.id) {
      guard let url = result.fileURL else {
        gone.insert(result.id)
        continue
      }
      do {
        try store.trash(url)
        gone.insert(result.id)
        removedPaths.insert(url.path)
      } catch {
        failures.append("\(url.lastPathComponent): \((error as? ImageStoreError).map(Self.describe) ?? error.localizedDescription)")
      }
    }
    guard !gone.isEmpty else { return failures }
    results.removeAll { gone.contains($0.id) }
    persistHistory(removing: removedPaths)
    // Older pictures of the history take the places that were freed.
    Task { await restoreHistory() }
    return failures
  }

  private nonisolated static func describe(_ error: ImageStoreError) -> String {
    switch error {
    case .cannotWrite(let reason), .cannotTrash(let reason): reason
    }
  }

  /// Hides a failure message.
  public func dismissFailure() {
    if case .failed = phase { phase = .idle }
  }

  /// Encodes and writes the images away from the main actor; an image that cannot be saved
  /// is kept with the reason.
  private nonisolated static func save(
    _ images: [CGImage], floats: [FloatImageMaker?], of job: GenerationJob, elapsed: TimeInterval, in store: any ImageStore,
    finish: (@Sendable (CGImage) -> CGImage)?
  ) async -> [GeneratedImage] {
    await Task.detached(priority: .userInitiated) {
      let date = Date()
      return images.enumerated().map { index, received in
        let image = finish?(received) ?? received
        do {
          let url = try store.save(image, job: job, index: index, date: date, elapsed: elapsed)
          var hasTwin = false
          if index < floats.count, let float = floats[index]?() {
            // The PNG is the result: a twin that cannot be written is only logged.
            do {
              try FloatTIFF.write(float, besides: url)
              hasTwin = true
            } catch {
              Logger(subsystem: "DTHub", category: "output").error("Float TIFF not saved: \(String(describing: error))")
            }
          }
          var result = GeneratedImage(
            image: reduced(image, to: displayPixels), job: job, date: date, fileURL: url, saveError: nil,
            elapsed: elapsed)
          result.hasFloatTwin = hasTwin
          return result
        } catch {
          return GeneratedImage(image: image, job: job, date: date, fileURL: nil, saveError: String(describing: error), elapsed: elapsed)
        }
      }
    }.value
  }

  /// Writes a clip (its poster and its MP4 or frames) away from the main actor. The strip gets the poster reduced, with the clip's URL and
  /// length; if the MP4 cannot be written the first frame stays as an unsaved image with the reason. Nil for a clip with
  /// no frames.
  private nonisolated static func saveVideo(
    _ video: GeneratedVideo, of job: GenerationJob, elapsed: TimeInterval, in store: any ImageStore
  ) async -> GeneratedImage? {
    guard let first = video.frames.first else { return nil }
    return await Task.detached(priority: .userInitiated) {
      let date = Date()
      let length = video.framesPerSecond > 0 ? Double(video.frames.count) / video.framesPerSecond : nil
      do {
        let poster = try await store.saveVideo(video, job: job, date: date, elapsed: elapsed)
        var result = GeneratedImage(
          image: reduced(first, to: displayPixels), job: job, date: date, fileURL: poster, saveError: nil, elapsed: elapsed)
        // Read from the disk: the choice may have changed while the clip was being written.
        if PNGImageStore.hasFrames(forPoster: poster) {
          result.framesURL = PNGImageStore.framesURL(forPoster: poster)
        } else {
          result.videoURL = PNGImageStore.videoURL(forPoster: poster)
        }
        result.videoSeconds = length
        result.isPartialVideo = video.isPartial
        return result
      } catch {
        return GeneratedImage(
          image: first, job: job, date: date, fileURL: nil, saveError: String(describing: error), elapsed: elapsed)
      }
    }.value
  }

  /// Keeps a finished picture a plug-in made as a result: read from its file, saved in the store (the project's folder, with
  /// the metadata of `job` and the `elapsed` seconds the whole job took) and put first in the strip. False when the file
  /// cannot be read.
  public func adopt(fileAt url: URL, job: GenerationJob, elapsed: TimeInterval? = nil) async -> Bool {
    let store = store
    let adopted: GeneratedImage? = await Task.detached(priority: .userInitiated) {
      guard let image = PNGImageStore.image(at: url, maxPixel: 16_384) else { return nil }
      let date = Date()
      let shown = Self.reduced(image, to: Self.displayPixels)
      do {
        let saved = try store.save(image, job: job, index: 0, date: date, elapsed: elapsed)
        return GeneratedImage(image: shown, job: job, date: date, fileURL: saved, saveError: nil, elapsed: elapsed)
      } catch {
        return GeneratedImage(image: image, job: job, date: date, fileURL: nil, saveError: String(describing: error), elapsed: elapsed)
      }
    }.value
    guard let adopted else { return false }
    results.insert(adopted, at: 0)
    persistHistory()
    trimStrip()
    return true
  }

  /// `adopt`, started and not waited for: a plug-in's `contribute` is answered at once. `waitForAdoptions` waits for them.
  public func adoptLater(fileAt url: URL, job: GenerationJob, elapsed: TimeInterval? = nil) {
    adoptions.append(Task { await adopt(fileAt: url, job: job, elapsed: elapsed) })
  }

  /// Returns when every picture started with `adoptLater` is in the strip (or could not be). The queue calls it before it
  /// looks whether a run made a new result: a big montage takes a while to read and save.
  public func waitForAdoptions() async {
    while let next = adoptions.first {
      _ = await next.value
      if !adoptions.isEmpty { adoptions.removeFirst() }
    }
  }

  /// Writes an image as a PNG, away from the main actor; false when it cannot be written.
  private nonisolated static func writePNG(_ image: CGImage, to url: URL) async -> Bool {
    await Task.detached(priority: .userInitiated) {
      guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
      else { return false }
      CGImageDestinationAddImage(destination, image, nil)
      return CGImageDestinationFinalize(destination)
    }.value
  }

  /// The image scaled so that its long side is at most `maxPixel`; the same image when it is smaller
  /// already (or cannot be scaled).
  nonisolated static func reduced(_ image: CGImage, to maxPixel: Int) -> CGImage {
    let long = max(image.width, image.height)
    guard long > maxPixel else { return image }
    let scale = Double(maxPixel) / Double(long)
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ?? CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return image }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage() ?? image
  }
}
