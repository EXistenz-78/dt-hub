import Foundation

extension GeneratedImage {
  /// What is dragged out of the strip and revealed in the Finder: the MP4 or the folder of frames for a video,
  /// else the saved picture.
  public var exportURL: URL? { videoURL ?? framesURL ?? fileURL }

  /// The whole seconds the strip badge shows ("5 s"); nil for a picture, and for a clip without a length.
  public var videoBadgeSeconds: Int? {
    guard videoURL != nil || framesURL != nil, let seconds = videoSeconds, seconds > 0 else { return nil }
    return max(1, Int(seconds.rounded()))
  }
}
