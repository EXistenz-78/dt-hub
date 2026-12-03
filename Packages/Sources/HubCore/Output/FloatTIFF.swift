import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The 32-bit float TIFF saved next to a PNG: same name, extension `tiff`, tagged as made by DT Hub, so that
/// a TIFF of the user's with the same name is never taken for it.
public enum FloatTIFF {
  private static let software = "DT Hub"

  public static func url(besides png: URL) -> URL {
    png.deletingPathExtension().appendingPathExtension("tiff")
  }

  /// Writes the twin of `png`; a file already there is left as it is and reported.
  @discardableResult
  public static func write(_ image: CGImage, besides png: URL) throws -> URL {
    let url = url(besides: png)
    guard !FileManager.default.fileExists(atPath: url.path) else { throw ImageStoreError.cannotWrite(url.path) }
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.tiff.identifier as CFString, 1, nil)
    else { throw ImageStoreError.cannotWrite(url.path) }
    let properties: [CFString: Any] = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFSoftware: software]]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      try? FileManager.default.removeItem(at: url)
      throw ImageStoreError.cannotWrite(url.path)
    }
    return url
  }

  public static func isOurs(_ url: URL) -> Bool {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
    else { return false }
    return tiff[kCGImagePropertyTIFFSoftware] as? String == software
  }

  public static func exists(besides png: URL) -> Bool {
    let url = url(besides: png)
    return FileManager.default.fileExists(atPath: url.path) && isOurs(url)
  }
}
