import Foundation

/// The folder images are saved in (spec §7, Preferences › Output), kept in UserDefaults.
public struct OutputSettingsStore {
  private let defaults: UserDefaults
  static let key = "output.folder"

  public init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  /// ~/Pictures/DT Hub.
  public static var defaultFolder: URL {
    FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DT Hub", isDirectory: true)
  }

  public func folder() -> URL {
    guard let path = defaults.string(forKey: Self.key), !path.isEmpty else { return Self.defaultFolder }
    return URL(fileURLWithPath: path, isDirectory: true)
  }

  static let floatKey = "output.floatTIFF"

  /// Whether a 32-bit float TIFF is saved next to each PNG; off until chosen.
  public func savesFloatTIFF() -> Bool { defaults.bool(forKey: Self.floatKey) }

  public func setSavesFloatTIFF(_ value: Bool) {
    defaults.set(value, forKey: Self.floatKey)
  }

  static let videoFramesKey = "output.videoFrames"

  /// Whether a generated clip is saved as a folder of frames instead of an MP4; off until chosen.
  public func savesVideoAsFrames() -> Bool { defaults.bool(forKey: Self.videoFramesKey) }

  public func setSavesVideoAsFrames(_ value: Bool) {
    defaults.set(value, forKey: Self.videoFramesKey)
  }

  public func setFolder(_ url: URL) {
    defaults.set(url.path, forKey: Self.key)
  }
}
