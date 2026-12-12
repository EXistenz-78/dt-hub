import CoreGraphics
import Foundation
import Metal

/// The blur on the GPU: one compute pass over the picture and a map of blur radii (`RFBlurPlan.circleOfConfusion`).
final class RFRenderer: @unchecked Sendable {
  enum Failure: Error, Equatable {
    case noMetal
    case badRadiusMap
    case cannotRead
    case cannotRun
  }

  private struct Params {
    var width: UInt32
    var height: UInt32
    var maxRadius: Float
  }

  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let pipeline: MTLComputePipelineState
  private let across: MTLComputePipelineState
  private let down: MTLComputePipelineState
  /// One render at a time: the textures are made for each, but the queue is shared.
  private let lock = NSLock()

  init() throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
      throw Failure.noMetal
    }
    let library = try device.makeLibrary(source: RFShader.source, options: nil)
    guard let function = library.makeFunction(name: "refocusBlur"),
      let acrossFunction = library.makeFunction(name: "foregroundAcross"),
      let downFunction = library.makeFunction(name: "foregroundDown")
    else { throw Failure.cannotRun }
    self.device = device
    self.queue = queue
    self.pipeline = try device.makeComputePipelineState(function: function)
    self.across = try device.makeComputePipelineState(function: acrossFunction)
    self.down = try device.makeComputePipelineState(function: downFunction)
  }

  /// `coc` has one radius, in pixels, for each pixel of the picture, row by row; radii above `maxRadius` count as it. A
  /// negative radius is a foreground: its blur spreads over what lies behind it, even a sharp background.
  func render(_ image: CGImage, coc: [Float], maxRadius: Float) throws -> CGImage {
    let width = image.width, height = image.height
    guard coc.count == width * height, width > 0, height > 0 else { throw Failure.badRadiusMap }
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    guard
      let context = CGContext(
        data: &rgba, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw Failure.cannotRead }
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

    let description = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
    description.usage = [.shaderRead, .shaderWrite]
    description.storageMode = .shared
    guard let source = device.makeTexture(descriptor: description), let output = device.makeTexture(descriptor: description),
      let radii = device.makeBuffer(bytes: coc, length: coc.count * MemoryLayout<Float>.stride, options: .storageModeShared),
      let partial = device.makeBuffer(length: coc.count * MemoryLayout<Float>.stride, options: .storageModePrivate),
      let reach = device.makeBuffer(length: coc.count * MemoryLayout<Float>.stride, options: .storageModePrivate)
    else { throw Failure.cannotRun }
    source.replace(
      region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: rgba, bytesPerRow: width * 4)

    var params = Params(width: UInt32(width), height: UInt32(height), maxRadius: maxRadius)
    try lock.withLock {
      guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else {
        throw Failure.cannotRun
      }
      let group = MTLSize(width: 16, height: 16, depth: 1)
      let grid = MTLSize(width: width, height: height, depth: 1)
      // How far a blurred foreground nearby reaches every pixel: along the rows, then down the columns.
      encoder.setComputePipelineState(across)
      encoder.setBuffer(radii, offset: 0, index: 0)
      encoder.setBuffer(partial, offset: 0, index: 1)
      encoder.setBytes(&params, length: MemoryLayout<Params>.stride, index: 2)
      encoder.dispatchThreads(grid, threadsPerThreadgroup: group)
      encoder.setComputePipelineState(down)
      encoder.setBuffer(partial, offset: 0, index: 0)
      encoder.setBuffer(reach, offset: 0, index: 1)
      encoder.dispatchThreads(grid, threadsPerThreadgroup: group)
      encoder.setComputePipelineState(pipeline)
      encoder.setTexture(source, index: 0)
      encoder.setTexture(output, index: 1)
      encoder.setBuffer(radii, offset: 0, index: 0)
      encoder.setBytes(&params, length: MemoryLayout<Params>.stride, index: 1)
      encoder.setBuffer(reach, offset: 0, index: 2)
      encoder.dispatchThreads(grid, threadsPerThreadgroup: group)
      encoder.endEncoding()
      commands.commit()
      commands.waitUntilCompleted()
      if commands.status != .completed { throw Failure.cannotRun }
    }

    output.getBytes(&rgba, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    guard
      let provider = CGDataProvider(data: Data(rgba) as CFData),
      let result = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent)
    else { throw Failure.cannotRead }
    return result
  }
}
