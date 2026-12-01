import CoreGraphics

/// A picture of one colour, for the canvas and the Moodboard.
public enum SolidColorImage {
  /// sRGB, 8 bits per channel. Nil for an empty size.
  public static func make(width: Int, height: Int, red: UInt8, green: UInt8, blue: UInt8) -> CGImage? {
    guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
      let color = CGColor(
        colorSpace: space, components: [CGFloat(red) / 255, CGFloat(green) / 255, CGFloat(blue) / 255, 1])
    else { return nil }
    context.setFillColor(color)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()
  }
}
