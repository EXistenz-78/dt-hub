import CoreGraphics
import Foundation
import HubKit

/// Two pictures of the Results strip shown one over the other, with a divider: which two, in which order, and the
/// numbers of the view (spec `2026-12-01-compare-risultati-design.md`).
public struct ResultCompare: Equatable, Sendable {
  /// The older picture, shown left of the divider ("A").
  public let before: UUID
  /// The newer one, right of it ("B").
  public let after: UUID

  /// Exactly two selected pictures, neither a clip, and nothing being generated; nil otherwise.
  public static func of(selected: Set<UUID>, newestFirst: [GeneratedImage], isRunning: Bool) -> ResultCompare? {
    guard !isRunning, selected.count == 2 else { return nil }
    let pair = newestFirst.filter { selected.contains($0.id) }
    guard pair.count == 2, !pair.contains(where: { $0.videoURL != nil || $0.job.isVideo }) else { return nil }
    return ResultCompare(before: pair[1].id, after: pair[0].id)
  }

  /// "A" or "B" for the two compared, nil for any other picture.
  public func letter(of id: UUID) -> String? {
    id == before ? "A" : id == after ? "B" : nil
  }

  /// Where the divider goes for a pointer at `x` in a view `width` wide: a fraction from 0 to 1 (half when the view
  /// has no width).
  public static func divider(x: CGFloat, width: CGFloat) -> CGFloat {
    guard width > 0 else { return 0.5 }
    return min(max(x / width, 0), 1)
  }

  /// The size the shared zoom is bounded by, from the two fitted pictures: panning reaches the edges of both.
  public static func panBounds(_ a: CGSize, _ b: CGSize) -> CGSize {
    CGSize(width: max(a.width, b.width), height: max(a.height, b.height))
  }

  /// The whole picture, read from its file (the strip keeps a reduced one); the one in memory when the file is gone.
  public static func fullImage(of result: GeneratedImage) -> CGImage {
    result.fileURL.flatMap { PNGImageStore.image(at: $0, maxPixel: 16_384) } ?? result.image
  }
}
