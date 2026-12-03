import CoreGraphics
import Foundation
import Testing
@testable import DrawThingsClient

@Suite("Tensor float image")
struct TensorFloatImageTests {
    private func tensor(_ values: [Float16], width: Int, height: Int, channels: Int, format: UInt32 = 0x02) -> Data {
        var header = [UInt32](repeating: 0, count: 17)
        header.replaceSubrange(0..<9, with: [0, 0x1, format, 0x20000, 0, 1, UInt32(height), UInt32(width), UInt32(channels)])
        return header.withUnsafeBytes { Data($0) } + values.withUnsafeBytes { Data($0) }
    }

    /// The stored floats, as they are in the image's own buffer.
    private func floats(_ image: CGImage) throws -> [Float] {
        let data = try #require(image.dataProvider?.data as Data?)
        return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    private func close(_ a: Float, _ b: Float) -> Bool { abs(a - b) < 0.001 }

    @Test func rgbIsMappedToLinearWithoutClamp() throws {
        let image = try #require(try ImageHelpers.dtTensorToFloatCGImage(tensor([-1.2, 0, 1.2], width: 1, height: 1, channels: 3)))
        #expect(image.bitsPerComponent == 32)
        #expect(image.colorSpace?.name == CGColorSpace.extendedLinearSRGB)
        let out = try floats(image)
        #expect(close(out[0], -0.01002))
        #expect(close(out[1], 0.21404))
        #expect(close(out[2], 1.2428))
    }

    @Test func planarTensorMatchesInterleaved() throws {
        let a = try #require(try ImageHelpers.dtTensorToFloatCGImage(tensor([-1, 0, 1, 1, 0, -1], width: 2, height: 1, channels: 3)))
        let b = try #require(try ImageHelpers.dtTensorToFloatCGImage(tensor([-1, 1, 0, 0, 1, -1], width: 2, height: 1, channels: 3, format: 0x01)))
        #expect(try floats(a) == floats(b))
    }

    @Test func argbKeepsAlpha() throws {
        let image = try #require(try ImageHelpers.dtTensorToFloatCGImage(tensor([0.5, 1, -1, -1], width: 1, height: 1, channels: 4)))
        #expect(image.alphaInfo == .last)
        let out = try floats(image)
        #expect(close(out[0], 1) && close(out[1], 0) && close(out[2], 0) && close(out[3], 0.5))
    }

    @Test func nonFiniteBecomesGray() throws {
        let rgb = try floats(try #require(try ImageHelpers.dtTensorToFloatCGImage(tensor([.nan, .infinity, 0], width: 1, height: 1, channels: 3))))
        #expect(close(rgb[0], 0.21404) && close(rgb[1], 0.21404))
        let argb = try floats(try #require(try ImageHelpers.dtTensorToFloatCGImage(tensor([.nan, 0, 0, 0], width: 1, height: 1, channels: 4))))
        #expect(argb[3] == 1)
    }

    @Test func latentChannelsGiveNil() throws {
        #expect(try ImageHelpers.dtTensorToFloatCGImage(tensor([Float16](repeating: 0, count: 16), width: 1, height: 1, channels: 16)) == nil)
    }

    @Test func truncatedTensorThrows() {
        #expect(throws: (any Error).self) {
            try ImageHelpers.dtTensorToFloatCGImage(tensor([0], width: 2, height: 2, channels: 3))
        }
    }
}
