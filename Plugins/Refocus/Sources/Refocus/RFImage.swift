import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Opens a picture for the plug-in: the way the user sees it (EXIF orientation applied), at its own size, always 8-bit
/// sRGB (transparency over black, so the model never sees a hole). Also the small image and depth-map helpers.
enum RFImage {
  static func load(data: Data) -> CGImage? {
    guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return load(source)
  }

  static func load(file: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
    return load(source)
  }

  private static func load(_ source: CGImageSource) -> CGImage? {
    guard CGImageSourceGetCount(source) > 0,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
    else { return nil }
    // The thumbnail call applies the orientation; asked for the full size it gives the picture upright.
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: max(width, height),
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
    return rgb(image)
  }

  /// The picture as 8-bit sRGB without alpha, over black.
  static func rgb(_ image: CGImage) -> CGImage? {
    guard
      let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.fill(rect)
    context.interpolationQuality = .high
    context.draw(image, in: rect)
    return context.makeImage()
  }

  /// The picture with its long side at most `longSide`, the proportions kept; a smaller picture is returned as it is.
  static func resized(_ image: CGImage, longSide: Int) -> CGImage? {
    let long = max(image.width, image.height)
    guard long > longSide, longSide > 0 else { return image }
    let scale = Double(longSide) / Double(long)
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    guard
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()
  }

  /// A depth map at another size, smoothly (a high-quality resampling of the floats).
  static func resample(_ map: RFDepthMap, toWidth width: Int, height: Int) -> RFDepthMap {
    guard width > 0, height > 0, map.width > 0, map.height > 0, map.near.count == map.width * map.height else {
      return RFDepthMap(width: max(width, 0), height: max(height, 0), near: [Float](repeating: 0, count: max(width, 0) * max(height, 0)))
    }
    if map.width == width && map.height == height { return map }
    var source = map.near
    var output = [Float](repeating: 0, count: width * height)
    source.withUnsafeMutableBufferPointer { sourcePointer in
      output.withUnsafeMutableBufferPointer { outputPointer in
        var input = vImage_Buffer(
          data: sourcePointer.baseAddress, height: vImagePixelCount(map.height), width: vImagePixelCount(map.width),
          rowBytes: map.width * MemoryLayout<Float>.stride)
        var result = vImage_Buffer(
          data: outputPointer.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width),
          rowBytes: width * MemoryLayout<Float>.stride)
        vImageScale_PlanarF(&input, &result, nil, vImage_Flags(kvImageHighQualityResampling))
      }
    }
    // The high-quality resampling rings a little at steps; a depth map must stay inside the range it came with.
    if let low = map.near.min(), let high = map.near.max() { output = output.map { min(max($0, low), high) } }
    return RFDepthMap(width: width, height: height, near: output)
  }

  /// The pixels as RGBA bytes (alpha 255), row by row.
  static func rgbaBytes(_ image: CGImage) -> [UInt8]? {
    var bytes = [UInt8](repeating: 255, count: image.width * image.height * 4)
    guard
      let context = CGContext(
        data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return bytes
  }

  static func image(rgba: [UInt8], width: Int, height: Int) -> CGImage? {
    guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
      shouldInterpolate: false, intent: .defaultIntent)
  }

  static func png(_ image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }

  /// A grey picture of one byte a pixel, row by row.
  static func grey(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
    guard bytes.count == width * height, width > 0, height > 0, let provider = CGDataProvider(data: Data(bytes) as CFData)
    else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
      provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }
}
