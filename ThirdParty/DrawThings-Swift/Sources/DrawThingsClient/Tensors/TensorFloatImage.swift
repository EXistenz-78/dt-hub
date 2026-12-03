//  Float images of final tensors (DT Hub patch, see PATCH.md).

import CoreGraphics
import Foundation

extension ImageHelpers {
    /// A 32-bit float, extended linear sRGB image of a **final** (decoded) tensor, with nothing clamped.
    /// 3 channels are RGB in -1...1; 4 channels are ARGB (alpha in 0...1, kept as it is). Nil for any other
    /// channel count (latents, patch-packed tensors).
    public static func dtTensorToFloatCGImage(_ tensorData: Data) throws -> CGImage? {
        guard tensorData.count >= TensorDecompression.headerSize else { throw ImageError.invalidData }
        let tensor = try TensorDecompression.decompressIfNeeded(tensorData)
        let header: [UInt32] = tensor.withUnsafeBytes { raw in
            (0..<17).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
        }
        let interleaved = header[2] == 0x02
        let height = Int(header[6])
        let width = Int(header[7])
        let channels = Int(header[8])
        guard channels == 3 || channels == 4 else { return nil }
        let (pixelCount, pixelOverflow) = width.multipliedReportingOverflow(by: height)
        let (valueCount, valueOverflow) = pixelCount.multipliedReportingOverflow(by: channels)
        guard width > 0, height > 0, !pixelOverflow, !valueOverflow,
              valueCount <= TensorDecompression.maxElements,
              tensor.count >= TensorDecompression.headerSize + valueCount * 2
        else { throw ImageError.invalidData }

        let hasAlpha = channels == 4
        let first = hasAlpha ? 1 : 0
        var pixels = [Float](repeating: 1, count: pixelCount * 4)
        tensor.withUnsafeBytes { raw in
            func value(_ pixel: Int, _ channel: Int) -> Float {
                let index = interleaved ? pixel * channels + channel : channel * pixelCount + pixel
                let bits = raw.loadUnaligned(fromByteOffset: TensorDecompression.headerSize + index * 2, as: UInt16.self)
                return withUnsafePointer(to: bits) { f16ToFloat($0, 0) }
            }
            for pixel in 0..<pixelCount {
                for color in 0..<3 {
                    let x = value(pixel, first + color)
                    pixels[pixel * 4 + color] = linear(x.isFinite ? (x + 1) / 2 : 0.5)
                }
                if hasAlpha {
                    let a = value(pixel, 0)
                    pixels[pixel * 4 + 3] = a.isFinite ? a : 1
                }
            }
        }

        let alpha: CGImageAlphaInfo = hasAlpha ? .last : .noneSkipLast
        let info = CGBitmapInfo(rawValue: alpha.rawValue | CGBitmapInfo.floatComponents.rawValue
                                | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB),
              let provider = CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 32, bitsPerPixel: 128,
                                  bytesPerRow: width * 16, space: space, bitmapInfo: info, provider: provider,
                                  decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ImageError.conversionFailed }
        return image
    }

    /// The sRGB decoding curve, mirrored for values below zero.
    private static func linear(_ v: Float) -> Float {
        let a = abs(v)
        let l = a <= 0.04045 ? a / 12.92 : powf((a + 0.055) / 1.055, 2.4)
        return v < 0 ? -l : l
    }
}
