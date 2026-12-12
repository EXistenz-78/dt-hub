import CoreGraphics

/// Where a click in the view lands on the picture. The picture is shown aspect-fit, so the view has bars on two sides
/// when the proportions differ; a click on a bar is no click on the picture.
enum RFFocusMapper {
  /// The part of the view the picture covers.
  static func frame(in view: CGSize, imageSize: CGSize) -> CGRect? {
    guard view.width > 0, view.height > 0, imageSize.width > 0, imageSize.height > 0 else { return nil }
    let scale = min(view.width / imageSize.width, view.height / imageSize.height)
    let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    return CGRect(x: (view.width - size.width) / 2, y: (view.height - size.height) / 2, width: size.width, height: size.height)
  }

  /// The click as fractions (0…1, from the top left) of the picture, or nil on a bar.
  static func fraction(point: CGPoint, in view: CGSize, imageSize: CGSize) -> CGPoint? {
    guard let frame = frame(in: view, imageSize: imageSize),
      point.x >= frame.minX, point.x <= frame.maxX, point.y >= frame.minY, point.y <= frame.maxY
    else { return nil }
    return CGPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)
  }

  /// The place in the view of a point given as fractions of the picture (for the marker).
  static func point(fraction: CGPoint, in view: CGSize, imageSize: CGSize) -> CGPoint {
    guard let frame = frame(in: view, imageSize: imageSize) else { return .zero }
    return CGPoint(x: frame.minX + fraction.x * frame.width, y: frame.minY + fraction.y * frame.height)
  }
}
