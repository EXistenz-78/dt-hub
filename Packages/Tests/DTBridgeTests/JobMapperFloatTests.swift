import CoreGraphics
import DrawThingsClient
import Foundation
import Testing

@testable import DTBridge

struct JobMapperFloatTests {
  /// A 1×1 RGB tensor of one value.
  func tensor(_ value: Float16) -> Data {
    var header = [UInt32](repeating: 0, count: 17)
    header.replaceSubrange(0..<9, with: [0, 0x1, 0x02, 0x20000, 0, 1, 1, 1, 3])
    return header.withUnsafeBytes { Data($0) } + [value, value, value].withUnsafeBytes { Data($0) }
  }

  func completed(_ tensors: [Data]) -> GenerationEvent {
    let request = GenerationRequest(prompt: "p", negativePrompt: "", configuration: DrawThingsConfiguration())
    return .completed(
      GenerationResult(
        request: request, images: tensors.map { _ in TestImages.make(width: 1, height: 1)! }, audio: [],
        media: MediaProfile(family: .flux, isVideo: false, frameRate: 24, audioSampleRate: nil),
        startedAt: Date(), completedAt: Date(), tensors: tensors))
  }

  func red(_ image: CGImage?) throws -> Float {
    let data = try #require(image?.dataProvider?.data as Data?)
    return data.withUnsafeBytes { $0.load(as: Float.self) }
  }

  @Test func takesTheLastExpectedTensors() throws {
    let event = completed([tensor(-1), tensor(0), tensor(1)])
    let floats = try #require(JobMapper.floatImages(for: event, expected: 2, videoFPS: nil))
    #expect(floats.count == 2)
    #expect(abs(try red(floats[0]?()) - 0.21404) < 0.001)
    #expect(abs(try red(floats[1]?()) - 1) < 0.001)
  }

  @Test func badTensorLeavesItsPlaceEmpty() throws {
    let floats = try #require(JobMapper.floatImages(for: completed([Data([1]), tensor(1)]), expected: 2, videoFPS: nil))
    #expect(floats[0]?() == nil && floats[1]?() != nil)
  }

  @Test func videoAndNoTensorsHaveNoFloats() {
    #expect(JobMapper.floatImages(for: completed([tensor(0)]), expected: 1, videoFPS: 24) == nil)
    #expect(JobMapper.floatImages(for: completed([]), expected: 1, videoFPS: nil) == nil)
  }
}
