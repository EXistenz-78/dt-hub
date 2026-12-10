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
    var depth: CGImage?
    if wantsDepth {
      // The picture's own part of the point map and of the mask: the padding would spoil both the shift and the stretch.
      var points = [Float](repeating: 0, count: place.width * place.height * 3)
      var mask = [Float](repeating: 0, count: place.width * place.height)
      for y in 0..<place.height {
        for x in 0..<place.width {
          let to = y * place.width + x, from = (y + place.y) * input.width + (x + place.x)
          mask[to] = geometry.mask[from]
          for channel in 0..<3 {
            points[channel * place.width * place.height + to] = geometry.points[channel * input.width * input.height + from]
          }
        }
      }
      let grey = MoGeDepth.map(points: points, mask: mask, width: place.width, height: place.height)
      guard let sized = MoGeDepth.resizedGrey(grey, width: source.width, height: source.height) else {
        throw DPDepthError.cannotResize
      }
      depth = sized
    }
    return (normal, depth)
  }
}
