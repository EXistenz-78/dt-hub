import Foundation

enum PSViewMode: String, Codable, Sendable { case plane, sphere }

/// What the sphere view shows: the canvas (stickers on green, editable) or the last result of the project (view only).
enum PSSource: String, Codable, Sendable { case canvas, result }

/// The last cutout: where it was taken, how big, and which pictures it is tied to, so «put back» can place a retouched version.
struct PSCutoutMemory: Codable, Equatable, Sendable {
  var yaw: Double
  var pitch: Double
  var fov: Double
  var width: Int
  var height: Int
  /// The result that was the newest when the cutout was taken; a retouch is a result that differs from it.
  var resultPathAtExtraction: String?
  /// The retouched picture already put back once: both «put back» buttons keep working on it after the montage became the newest result.
  var patchPath: String?
}

/// Normal runs the preset without the refiner, Fast the one with it.
enum PanoMode: String, Codable, Sendable { case normal, fast }

/// What the plug-in remembers for a project (`state.json`). The order of `stickers` is the order of the layers: the last one is on top.
struct PanoState: Codable, Equatable, Sendable {
  static let currentVersion = 1
  static let fileName = "state.json"

  var version = PanoState.currentVersion
  var stickers: [Sticker] = []
  var selectedID: UUID?
  var description = ""
  var mode = PanoMode.normal
  var guides = true
  var viewMode = PSViewMode.plane
  var source = PSSource.canvas
  var camera = PSCamera()
  var lastCutout: PSCutoutMemory?
  /// The size of the panorama (2:1): the canvas is drawn at it and the pass runs at it.
  var size = PSSizes.standard

  init() {}

  /// Every field has a default and the new ones are read leniently: a file from before the sphere view loads, and a malformed new field falls back
  /// without costing the rest.
  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    version = try c.decode(Int.self, forKey: .version)
    // The fields of the first version are strict, as they always were: a damaged file is set aside as `.bak`, never read half.
    stickers = try c.decode([Sticker].self, forKey: .stickers)
    selectedID = try c.decodeIfPresent(UUID.self, forKey: .selectedID)
    description = try c.decode(String.self, forKey: .description)
    mode = try c.decode(PanoMode.self, forKey: .mode)
    guides = try c.decode(Bool.self, forKey: .guides)
    viewMode = (try? c.decodeIfPresent(PSViewMode.self, forKey: .viewMode)) ?? .plane
    source = (try? c.decodeIfPresent(PSSource.self, forKey: .source)) ?? .canvas
    camera = (try? c.decodeIfPresent(PSCamera.self, forKey: .camera)) ?? PSCamera()
    camera.clamp()
    lastCutout = (try? c.decodeIfPresent(PSCutoutMemory.self, forKey: .lastCutout)) ?? nil
    size = (try? c.decodeIfPresent(PSSize.self, forKey: .size)).flatMap { $0 }.flatMap { PSSizes.isValid($0) ? $0 : nil } ?? PSSizes.standard
  }

  /// The file of the folder, or an empty state: a missing file is just empty; one that cannot be read, or that a newer plug-in wrote,
  /// is set aside as `state.json.bak` (replacing an older backup) and the state starts empty.
  static func load(from folder: URL) -> PanoState {
    let url = folder.appendingPathComponent(fileName)
    guard let data = try? Data(contentsOf: url) else { return PanoState() }
    if let state = try? JSONDecoder().decode(PanoState.self, from: data), state.version <= currentVersion { return state }
    let backup = folder.appendingPathComponent(fileName + ".bak")
    try? FileManager.default.removeItem(at: backup)
    try? FileManager.default.moveItem(at: url, to: backup)
    return PanoState()
  }

  func save(to folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
    try encoder.encode(self).write(to: folder.appendingPathComponent(Self.fileName), options: .atomic)
  }
}
