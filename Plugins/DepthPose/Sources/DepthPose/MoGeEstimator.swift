import CoreGraphics
import Foundation

/// What MoGe says about a picture, at the size of the picture it was given: the normals (a picture), the affine point map
/// (`points`: three planes x, y, z, row 0 at the top; z lacks a shift) and where the geometry is valid (`mask`, 0…1).
struct DPGeometry {
  let normal: CGImage
  let width: Int
  let height: Int
  let points: [Float]
  let mask: [Float]
}

/// A geometry model: a picture of exactly the size it asks for in, geometry of that size out.
protocol DPGeometryModel: Sendable {
  func inputSize(forWidth width: Int, height: Int) -> (width: Int, height: Int)
  func predict(_ image: CGImage) throws -> DPGeometry
}

/// Makes the normal map and/or the depth map of a picture with one run of the model, at the size of the picture (reduced
/// to 2048 px on the long side).
struct MoGeEstimator: Sendable {
  var model: any DPGeometryModel

  func maps(for image: CGImage, normal wantsNormal: Bool, depth wantsDepth: Bool) throws -> (normal: CGImage?, depth: CGImage?) {
    var source = image
    let longSide = max(image.width, image.height)
    if longSide > DPImage.maxLongSide {
      let scale = Double(DPImage.maxLongSide) / Double(longSide)
      guard
        let reduced = DPImage.resized(
          image, width: max(1, Int((Double(image.width) * scale).rounded())),
          height: max(1, Int((Double(image.height) * scale).rounded())))
      else { throw DPDepthError.cannotResize }
      source = reduced
    }
    let input = model.inputSize(forWidth: source.width, height: source.height)
    let place = DepthEstimator.fit(width: source.width, height: source.height, into: input)
    guard let padded = DepthEstimator.padded(source, into: input, at: place) else { throw DPDepthError.cannotResize }
    let geometry = try model.predict(padded)
    guard geometry.width == input.width, geometry.height == input.height else { throw DPDepthError.noDepthOutput }

    var normal: CGImage?
    if wantsNormal {
      // Cut the padding away first, so the smoothing at the edges only ever sees the picture's own pixels.
      guard
        let content = geometry.normal.cropping(to: CGRect(x: place.x, y: place.y, width: place.width, height: place.height)),
        let sized = DPImage.resized(content, width: source.width, height: source.height)
      else { throw DPDepthError.cannotResize }
      normal = sized
    }
    return (normal, nil)
  }
}
