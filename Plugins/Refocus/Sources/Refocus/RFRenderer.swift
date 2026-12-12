import CoreGraphics
import Foundation
import Metal

/// The blur on the GPU: the picture's depth levels (`RFBlurPlan.levels`) blurred one over the other, far to near, each
/// by the radius of its level (`RFBlurPlan.radii`).
final class RFRenderer: @unchecked Sendable {
  enum Failure: Error, Equatable {
    case noMetal
    case badRadiusMap
    case cannotRead
    case cannotRun
  }

  /// Mirrors `Layer` in the shader.
  private struct Layer {
    var width: UInt32
    var height: UInt32
    var low: UInt32 = 0
    var high: UInt32 = 0
    var radius: Float = 0
    var left: UInt32 = 0
    var top: UInt32 = 0
    var firstRow: UInt32 = 0
    var endRow: UInt32 = 0
    var boost: Float = 0
    var catEye: Float = 0
    var originY: UInt32 = 0
    var frameWidth: UInt32 = 0
    var frameHeight: UInt32 = 0
  }

  /// Levels blurred together (next to each other, with the same radius) and where their pixels are.
  private struct Pass {
    var low: Int
    var high: Int
    var radius: Float
    var minX: Int
    var maxX: Int
    var minY: Int
    var maxY: Int
  }

  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let rows: MTLComputePipelineState
  private let over: MTLComputePipelineState
  private let resolve: MTLComputePipelineState
  /// One render at a time: the textures are made for each, but the queue is shared.
  private let lock = NSLock()

  init() throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
      throw Failure.noMetal
    }
    let library = try device.makeLibrary(source: RFShader.source, options: nil)
    guard let rowsFunction = library.makeFunction(name: "layerRows"),
      let overFunction = library.makeFunction(name: "layerOver"),
      let resolveFunction = library.makeFunction(name: "layerResolve")
    else { throw Failure.cannotRun }
    self.device = device
    self.queue = queue
    self.rows = try device.makeComputePipelineState(function: rowsFunction)
    self.over = try device.makeComputePipelineState(function: overFunction)
    self.resolve = try device.makeComputePipelineState(function: resolveFunction)
  }

  /// The passes, far to near. Neighbouring levels with the same radius go together: the whole zone in focus, and each
  /// side beyond the largest blur.
  private static func passes(levels: [UInt8], radii: [Float], width: Int, height: Int) -> [Pass] {
    var found = [Pass?](repeating: nil, count: RFBlurPlan.levelCount)
    for y in 0..<height {
      for x in 0..<width {
        let level = min(Int(levels[y * width + x]), RFBlurPlan.levelCount - 1)
        if var box = found[level] {
          box.minX = min(box.minX, x)
          box.maxX = max(box.maxX, x)
          box.maxY = y
          found[level] = box
        } else {
          found[level] = Pass(low: level, high: level, radius: radii[level], minX: x, maxX: x, minY: y, maxY: y)
        }
      }
    }
    var passes: [Pass] = []
    for level in found.compactMap({ $0 }) {
      if var last = passes.last, abs(last.radius - level.radius) < 1e-3 {
        last.high = level.high
        last.minX = min(last.minX, level.minX)
        last.maxX = max(last.maxX, level.maxX)
        last.minY = min(last.minY, level.minY)
        last.maxY = max(last.maxY, level.maxY)
        passes[passes.count - 1] = last
      } else {
        passes.append(level)
      }
    }
    return passes
  }

  /// `levels` has the depth level of each pixel of the picture, row by row (0 is the farthest); `radii` the blur radius,
  /// in pixels, of each of the `RFBlurPlan.levelCount` levels; `optics` the lens that draws the blur.
  func render(_ image: CGImage, levels: [UInt8], radii: [Float], optics: RFOptics = RFOptics()) throws -> CGImage {
    let width = image.width, height = image.height
    guard levels.count == width * height, radii.count == RFBlurPlan.levelCount, width > 0, height > 0 else {
      throw Failure.badRadiusMap
    }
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
      let levelBuffer = device.makeBuffer(bytes: levels, length: levels.count, options: .storageModeShared),
      let sums = device.makeBuffer(length: (width + 1) * height * 16, options: .storageModePrivate),
      let below = device.makeBuffer(length: width * height * 16, options: .storageModeShared)
    else { throw Failure.cannotRun }
    source.replace(
      region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: rgba, bytesPerRow: width * 4)
    memset(below.contents(), 0, below.length)

    let lens = optics.lens
    let frameWidth = optics.frameWidth > 0 ? optics.frameWidth : width
    let frameHeight = optics.frameHeight > 0 ? optics.frameHeight : height
    // The same for every pass and for the resolve, which undoes it.
    // Spread so that each stretch of the slider is felt (the effect goes as 1/(1-boost)); 0 is off, 1 is 0.98.
    let boost = 1 - pow(0.02, lens.highlights)
    let passes = Self.passes(levels: levels, radii: radii, width: width, height: height)
    try lock.withLock {
      let group = MTLSize(width: 16, height: 16, depth: 1)
      var pending: [MTLCommandBuffer] = []
      // One command buffer for each pass, so a big picture never keeps the GPU on one buffer for long.
      for pass in passes {
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else {
          throw Failure.cannotRun
        }
        let reach = pass.radius < 0.5 ? 0 : Int((pass.radius + 0.5).rounded(.up))
        let left = max(pass.minX - reach, 0), right = min(pass.maxX + reach + 1, width)
        let top = max(pass.minY - reach, 0), bottom = min(pass.maxY + reach + 1, height)
        var layer = Layer(
          width: UInt32(width), height: UInt32(height), low: UInt32(pass.low), high: UInt32(pass.high),
          radius: pass.radius, left: UInt32(left), top: UInt32(top), firstRow: UInt32(pass.minY),
          endRow: UInt32(pass.maxY + 1), boost: boost,
          catEye: lens.catEye, originY: UInt32(optics.originY), frameWidth: UInt32(frameWidth),
          frameHeight: UInt32(frameHeight))
        let table =
          reach > 0 ? RFAperture.rows(radius: pass.radius, blades: lens.blades, rotation: lens.rotation) : [SIMD2<Float>(1, -1)]
        guard let spans = device.makeBuffer(bytes: table, length: table.count * 8, options: .storageModeShared) else {
          throw Failure.cannotRun
        }
        encoder.setTexture(source, index: 0)
        encoder.setBuffer(levelBuffer, offset: 0, index: 0)
        encoder.setBytes(&layer, length: MemoryLayout<Layer>.stride, index: 1)
        encoder.setBuffer(sums, offset: 0, index: 2)
        encoder.setBuffer(below, offset: 0, index: 3)
        encoder.setBuffer(spans, offset: 0, index: 4)
        if reach > 0 {
          encoder.setComputePipelineState(rows)
          encoder.dispatchThreads(
            MTLSize(width: pass.maxY + 1 - pass.minY, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: min(rows.maxTotalThreadsPerThreadgroup, 64), height: 1, depth: 1))
        }
        encoder.setComputePipelineState(over)
        encoder.dispatchThreads(MTLSize(width: right - left, height: bottom - top, depth: 1), threadsPerThreadgroup: group)
        encoder.endEncoding()
        commands.commit()
        pending.append(commands)
      }
      guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else {
        throw Failure.cannotRun
      }
      var layer = Layer(width: UInt32(width), height: UInt32(height), boost: boost)
      encoder.setComputePipelineState(resolve)
      encoder.setTexture(output, index: 1)
      encoder.setBytes(&layer, length: MemoryLayout<Layer>.stride, index: 1)
      encoder.setBuffer(below, offset: 0, index: 3)
      encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1), threadsPerThreadgroup: group)
      encoder.endEncoding()
      commands.commit()
      commands.waitUntilCompleted()
      if commands.status != .completed || pending.contains(where: { $0.status != .completed }) { throw Failure.cannotRun }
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
